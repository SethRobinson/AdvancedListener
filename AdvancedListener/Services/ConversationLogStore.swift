import Foundation

struct ConversationLogSession: Identifiable, Codable, Equatable {
    let id: UUID
    var startedAt: Date
    var updatedAt: Date
    var entries: [TranscriptEntry]

    init(
        id: UUID = UUID(),
        startedAt: Date = Date(),
        updatedAt: Date = Date(),
        entries: [TranscriptEntry] = []
    ) {
        self.id = id
        self.startedAt = startedAt
        self.updatedAt = updatedAt
        self.entries = entries
    }

    init(
        id: UUID = UUID(),
        startedAt: Date = Date(),
        updatedAt: Date = Date(),
        turns: [TranscriptTurn]
    ) {
        self.init(
            id: id,
            startedAt: startedAt,
            updatedAt: updatedAt,
            entries: turns.flatMap(\.transcriptEntries)
        )
    }

    enum CodingKeys: String, CodingKey {
        case id
        case startedAt
        case updatedAt
        case entries
        case turns
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        startedAt = try container.decode(Date.self, forKey: .startedAt)
        updatedAt = try container.decode(Date.self, forKey: .updatedAt)

        if let decodedEntries = try container.decodeIfPresent([TranscriptEntry].self, forKey: .entries) {
            entries = decodedEntries
        } else {
            let legacyTurns = try container.decodeIfPresent([TranscriptTurn].self, forKey: .turns) ?? []
            entries = legacyTurns.flatMap(\.transcriptEntries)
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(startedAt, forKey: .startedAt)
        try container.encode(updatedAt, forKey: .updatedAt)
        try container.encode(entries, forKey: .entries)
    }

    var turnCount: Int {
        entries.count
    }

    var languageSummary: String {
        var languageNames: [String] = []
        for entry in entries {
            guard !languageNames.contains(entry.language.displayName) else { continue }
            languageNames.append(entry.language.displayName)
            if languageNames.count == 2 { break }
        }
        return languageNames.isEmpty ? "No languages" : languageNames.joined(separator: " / ")
    }

    var previewText: String {
        let text = entries
            .reversed()
            .lazy
            .compactMap { entry in
                let text = entry.text.trimmingCharacters(in: .whitespacesAndNewlines)
                return text.isEmpty ? nil : text
            }
            .first ?? "No transcript text"

        return text
    }

    static func mergedEntriesMirroringActiveSnapshot(
        current: [TranscriptEntry],
        snapshot: [TranscriptEntry],
        retainedEntryIDs: Set<UUID>
    ) -> [TranscriptEntry] {
        let snapshotIDs = Set(snapshot.map(\.id))
        let retained = current.filter { entry in
            retainedEntryIDs.contains(entry.id) &&
                !snapshotIDs.contains(entry.id) &&
                entry.isFinal &&
                !entry.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }

        return (retained + snapshot).sorted { $0.createdAt < $1.createdAt }
    }
}

final class ConversationLogStore {
    let directoryURL: URL

    private let fileManager: FileManager
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    init(directoryURL: URL? = nil, fileManager: FileManager = .default) {
        self.fileManager = fileManager
        self.directoryURL = directoryURL ?? Self.defaultDirectoryURL(fileManager: fileManager)

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        self.encoder = encoder

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        self.decoder = decoder
    }

    func loadSessions() throws -> [ConversationLogSession] {
        guard fileManager.fileExists(atPath: directoryURL.path) else { return [] }

        let urls = try fileManager.contentsOfDirectory(
            at: directoryURL,
            includingPropertiesForKeys: nil
        )

        return urls
            .filter { $0.pathExtension == "json" }
            .compactMap { url in
                guard let data = try? Data(contentsOf: url) else { return nil }
                return try? decoder.decode(ConversationLogSession.self, from: data)
            }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    func loadSession(id: UUID) throws -> ConversationLogSession {
        let data = try Data(contentsOf: fileURL(for: id))
        return try decoder.decode(ConversationLogSession.self, from: data)
    }

    func upsert(_ session: ConversationLogSession) throws {
        try fileManager.createDirectory(
            at: directoryURL,
            withIntermediateDirectories: true
        )
        let data = try encoder.encode(session)
        try data.write(to: fileURL(for: session.id), options: [.atomic])
    }

    func deleteSession(id: UUID) throws {
        let url = fileURL(for: id)
        guard fileManager.fileExists(atPath: url.path) else { return }
        try fileManager.removeItem(at: url)
    }

    func deleteSessions(ids: Set<UUID>) throws {
        for id in ids {
            try deleteSession(id: id)
        }
    }

    private func fileURL(for id: UUID) -> URL {
        directoryURL.appendingPathComponent(id.uuidString).appendingPathExtension("json")
    }

    private static func defaultDirectoryURL(fileManager: FileManager) -> URL {
        let baseURL = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory

        return baseURL
            .appendingPathComponent("Advanced Listener", isDirectory: true)
            .appendingPathComponent("Conversation Logs", isDirectory: true)
    }
}

enum ConversationLogExport {
    static func plainText(for session: ConversationLogSession) -> String {
        plainText(for: [session])
    }

    static func plainText(for sessions: [ConversationLogSession]) -> String {
        sessions
            .sorted { $0.startedAt < $1.startedAt }
            .map(plainTextBody(for:))
            .joined(separator: "\n\n---\n\n")
    }

    static func jsonData(for session: ConversationLogSession) throws -> Data {
        try jsonData(for: [session])
    }

    static func jsonData(for sessions: [ConversationLogSession]) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]

        if sessions.count == 1, let session = sessions.first {
            return try encoder.encode(session)
        }

        return try encoder.encode(sessions.sorted { $0.startedAt < $1.startedAt })
    }

    static func filenameBase(for session: ConversationLogSession) -> String {
        "Advanced Listener \(filenameDateFormatter.string(from: session.startedAt))"
    }

    static func filenameBase(for sessions: [ConversationLogSession]) -> String {
        if sessions.count == 1, let session = sessions.first {
            return filenameBase(for: session)
        }

        return "Advanced Listener Conversations"
    }

    private static func plainTextBody(for session: ConversationLogSession) -> String {
        var lines = [
            "Advanced Listener Conversation",
            "Started: \(displayDateFormatter.string(from: session.startedAt))",
            "Updated: \(displayDateFormatter.string(from: session.updatedAt))",
            "Entries: \(session.turnCount)",
            ""
        ]

        for entry in session.entries.sorted(by: { $0.createdAt < $1.createdAt }) {
            let label = entry.isPhrase ? "Held \(entry.laneKind.title)" : entry.laneKind.title
            lines.append("[\(displayTimeFormatter.string(from: entry.createdAt))] \(label)")
            lines.append("\(entry.language.displayName): \(entry.text)")
            lines.append("")
        }

        return lines.joined(separator: "\n")
    }

    private static let displayDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()

    private static let displayTimeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        return formatter
    }()

    private static let filenameDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH-mm"
        return formatter
    }()
}
