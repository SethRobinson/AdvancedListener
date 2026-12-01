import SwiftUI
import UniformTypeIdentifiers
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

struct ConversationLogsView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var viewModel: ListenerViewModel

    @State private var searchText = ""
    @State private var isEditing = false
    @State private var selectedSessionIDs = Set<UUID>()
    @State private var pendingDeleteIDs = Set<UUID>()
    @State private var isShowingDeleteConfirmation = false
    @State private var exportPayload: ConversationLogExportPayload?

    var body: some View {
        NavigationStack {
            Group {
                if groupedSessions.isEmpty {
                    ContentUnavailableView(
                        searchText.isEmpty ? "No Conversation Logs" : "No Matching Logs",
                        systemImage: "calendar.badge.clock",
                        description: Text(searchText.isEmpty ? "Saved conversations will appear here." : "Try a different search.")
                    )
                } else {
                    List {
                        ForEach(groupedSessions, id: \.date) { group in
                            Section {
                                ForEach(group.sessions) { session in
                                    if isEditing {
                                        ConversationLogSelectableRow(
                                            session: session,
                                            isSelected: selectedSessionIDs.contains(session.id)
                                        ) {
                                            toggleSelection(for: session)
                                        }
                                    } else {
                                        NavigationLink(value: session.id) {
                                            ConversationLogRow(session: session)
                                        }
                                    }
                                }
                            } header: {
                                Text(group.date, format: .dateTime.year().month().day())
                            }
                        }
                    }
                }
            }
            .navigationTitle("Conversation Logs")
            .navigationDestination(for: UUID.self) { sessionID in
                if let session = viewModel.loadConversationLogSession(id: sessionID) {
                    ConversationLogDetailView(session: session)
                } else {
                    ContentUnavailableView(
                        "Log Not Found",
                        systemImage: "exclamationmark.triangle",
                        description: Text("This conversation log may have been deleted.")
                    )
                }
            }
            .searchable(text: $searchText, prompt: "Search logs")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") {
                        dismiss()
                    }
                }

                ToolbarItem(placement: .automatic) {
                    Button(isEditing ? "Done" : "Edit") {
                        isEditing.toggle()
                        if !isEditing {
                            selectedSessionIDs.removeAll()
                        }
                    }
                }

                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button {
                            viewModel.refreshConversationLogs()
                        } label: {
                            Label("Refresh", systemImage: "arrow.clockwise")
                        }

                        Divider()

                        Button {
                            copySessions(selectedSessions)
                        } label: {
                            Label("Copy Selected", systemImage: "doc.on.doc")
                        }
                        .disabled(selectedSessions.isEmpty)

                        Button {
                            presentExport(for: selectedSessions, format: .text)
                        } label: {
                            Label("Export Selected Text", systemImage: "square.and.arrow.up")
                        }
                        .disabled(selectedSessions.isEmpty)

                        Button {
                            presentExport(for: selectedSessions, format: .json)
                        } label: {
                            Label("Export Selected JSON", systemImage: "curlybraces")
                        }
                        .disabled(selectedSessions.isEmpty)

                        Button(role: .destructive) {
                            pendingDeleteIDs = selectedSessionIDs
                            isShowingDeleteConfirmation = true
                        } label: {
                            Label("Delete Selected", systemImage: "trash")
                        }
                        .disabled(selectedSessionIDs.isEmpty)
                    } label: {
                        Label("Actions", systemImage: "ellipsis.circle")
                    }
                }
            }
            .confirmationDialog("Delete selected conversation logs?", isPresented: $isShowingDeleteConfirmation) {
                Button("Delete", role: .destructive) {
                    viewModel.deleteConversationLogSessions(ids: pendingDeleteIDs)
                    selectedSessionIDs.subtract(pendingDeleteIDs)
                    pendingDeleteIDs.removeAll()
                }
                Button("Cancel", role: .cancel) {
                    pendingDeleteIDs.removeAll()
                }
            }
            .fileExporter(
                isPresented: exportBinding,
                document: ConversationLogExportDocument(data: exportPayload?.data ?? Data()),
                contentType: exportPayload?.contentType ?? .plainText,
                defaultFilename: exportPayload?.filename ?? "Advanced Listener Conversations"
            ) { _ in
                exportPayload = nil
            }
            .onAppear {
                viewModel.refreshConversationLogs()
            }
            .onChange(of: isEditing) { _, isEditing in
                if !isEditing {
                    selectedSessionIDs.removeAll()
                }
            }
            #if os(iOS)
            .fullScreenCover(isPresented: studyPresentationBinding) {
                StudyView()
            }
            #else
            .sheet(isPresented: studyPresentationBinding) {
                StudyView()
            }
            #endif
        }
    }

    private var studyPresentationBinding: Binding<Bool> {
        Binding(
            get: {
                viewModel.isShowingStudy
            },
            set: { isPresented in
                if !isPresented {
                    viewModel.closeStudy()
                }
            }
        )
    }

    private var filteredSessions: [ConversationLogSession] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return viewModel.conversationLogSessions }
        return viewModel.conversationLogSessions.filter { sessionMatches($0, query: query) }
    }

    private var groupedSessions: [(date: Date, sessions: [ConversationLogSession])] {
        let calendar = Calendar.current
        let groups = Dictionary(grouping: filteredSessions) { session in
            calendar.startOfDay(for: session.startedAt)
        }

        return groups
            .map { (date: $0.key, sessions: $0.value.sorted { $0.startedAt > $1.startedAt }) }
            .sorted { $0.date > $1.date }
    }

    private var selectedSessions: [ConversationLogSession] {
        viewModel.conversationLogSessions
            .filter { selectedSessionIDs.contains($0.id) }
            .sorted { $0.startedAt < $1.startedAt }
    }

    private var exportBinding: Binding<Bool> {
        Binding(
            get: { exportPayload != nil },
            set: { isPresented in
                if !isPresented {
                    exportPayload = nil
                }
            }
        )
    }

    private func sessionMatches(_ session: ConversationLogSession, query: String) -> Bool {
        let lowercasedQuery = query.lowercased()
        let searchableText = ([session.languageSummary, session.previewText] + session.entries.flatMap {
            [
                $0.language.name,
                $0.laneKind.title,
                $0.text
            ]
        })
        .joined(separator: "\n")
        .lowercased()

        return searchableText.contains(lowercasedQuery)
    }

    private func copySessions(_ sessions: [ConversationLogSession]) {
        guard !sessions.isEmpty else { return }
        copyLogTextToPasteboard(ConversationLogExport.plainText(for: sessions))
    }

    private func toggleSelection(for session: ConversationLogSession) {
        if selectedSessionIDs.contains(session.id) {
            selectedSessionIDs.remove(session.id)
        } else {
            selectedSessionIDs.insert(session.id)
        }
    }

    private func presentExport(for sessions: [ConversationLogSession], format: ConversationLogExportFormat) {
        guard !sessions.isEmpty else { return }

        switch format {
        case .text:
            exportPayload = ConversationLogExportPayload(
                data: Data(ConversationLogExport.plainText(for: sessions).utf8),
                contentType: .plainText,
                filename: "\(ConversationLogExport.filenameBase(for: sessions)).txt"
            )
        case .json:
            guard let data = try? ConversationLogExport.jsonData(for: sessions) else { return }
            exportPayload = ConversationLogExportPayload(
                data: data,
                contentType: .json,
                filename: "\(ConversationLogExport.filenameBase(for: sessions)).json"
            )
        }
    }
}

private struct ConversationLogSelectableRow: View {
    let session: ConversationLogSession
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                    .frame(width: 24, height: 24)

                ConversationLogRow(session: session)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct ConversationLogRow: View {
    let session: ConversationLogSession

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline) {
                Text(session.startedAt, style: .time)
                    .font(.headline)
                Spacer()
                Text("\(session.turnCount) \(session.turnCount == 1 ? "entry" : "entries")")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Text(session.languageSummary)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(1)

            Text(session.previewText)
                .font(.body)
                .lineLimit(2)
        }
        .padding(.vertical, 4)
    }
}

private struct ConversationLogDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var viewModel: ListenerViewModel

    let session: ConversationLogSession

    @State private var searchText = ""
    @State private var isShowingDeleteConfirmation = false
    @State private var exportPayload: ConversationLogExportPayload?

    var body: some View {
        Group {
            if filteredEntries.isEmpty {
                ContentUnavailableView(
                    searchText.isEmpty ? "No Transcript Text" : "No Matches",
                    systemImage: "text.magnifyingglass",
                    description: Text(searchText.isEmpty ? "This saved conversation is empty." : "Try a different search.")
                )
            } else {
                ScrollView {
                    LazyVStack(spacing: 12) {
                        ForEach(filteredEntries) { entry in
                            TranscriptEntryCard(entry: entry)
                        }
                    }
                    .padding()
                }
                .background(Color.listenerGroupedBackground)
            }
        }
        .navigationTitle("Conversation")
        .searchable(text: $searchText, prompt: "Search conversation")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button {
                        copyLogTextToPasteboard(ConversationLogExport.plainText(for: session))
                    } label: {
                        Label("Copy Conversation", systemImage: "doc.on.doc")
                    }

                    Button {
                        presentExport(format: .text)
                    } label: {
                        Label("Export Text", systemImage: "square.and.arrow.up")
                    }

                    Button {
                        presentExport(format: .json)
                    } label: {
                        Label("Export JSON", systemImage: "curlybraces")
                    }

                    Divider()

                    Button(role: .destructive) {
                        isShowingDeleteConfirmation = true
                    } label: {
                        Label("Delete", systemImage: "trash")
                    }
                } label: {
                    Label("Actions", systemImage: "ellipsis.circle")
                }
            }
        }
        .confirmationDialog("Delete this conversation log?", isPresented: $isShowingDeleteConfirmation) {
            Button("Delete", role: .destructive) {
                viewModel.deleteConversationLogSessions(ids: [session.id])
                dismiss()
            }
            Button("Cancel", role: .cancel) {}
        }
        .fileExporter(
            isPresented: exportBinding,
            document: ConversationLogExportDocument(data: exportPayload?.data ?? Data()),
            contentType: exportPayload?.contentType ?? .plainText,
            defaultFilename: exportPayload?.filename ?? ConversationLogExport.filenameBase(for: session)
        ) { _ in
            exportPayload = nil
        }
    }

    private var filteredEntries: [TranscriptEntry] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return session.entries }
        let lowercasedQuery = query.lowercased()

        return session.entries.filter { entry in
            [
                entry.language.name,
                entry.laneKind.title,
                entry.text
            ]
            .joined(separator: "\n")
            .lowercased()
            .contains(lowercasedQuery)
        }
    }

    private var exportBinding: Binding<Bool> {
        Binding(
            get: { exportPayload != nil },
            set: { isPresented in
                if !isPresented {
                    exportPayload = nil
                }
            }
        )
    }

    private func presentExport(format: ConversationLogExportFormat) {
        switch format {
        case .text:
            exportPayload = ConversationLogExportPayload(
                data: Data(ConversationLogExport.plainText(for: session).utf8),
                contentType: .plainText,
                filename: "\(ConversationLogExport.filenameBase(for: session)).txt"
            )
        case .json:
            guard let data = try? ConversationLogExport.jsonData(for: session) else { return }
            exportPayload = ConversationLogExportPayload(
                data: data,
                contentType: .json,
                filename: "\(ConversationLogExport.filenameBase(for: session)).json"
            )
        }
    }
}

private enum ConversationLogExportFormat {
    case text
    case json
}

private struct ConversationLogExportPayload {
    let data: Data
    let contentType: UTType
    let filename: String
}

private struct ConversationLogExportDocument: FileDocument {
    static var readableContentTypes: [UTType] {
        [.plainText, .json]
    }

    var data: Data

    init(data: Data = Data()) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

private func copyLogTextToPasteboard(_ text: String) {
    #if canImport(UIKit)
    UIPasteboard.general.string = text
    #elseif canImport(AppKit)
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
    #endif
}
