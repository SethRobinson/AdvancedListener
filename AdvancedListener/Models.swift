import Foundation
import NaturalLanguage

enum OpenAIModels {
    static let liveTranscription = "gpt-live-transcribe"
    static let interpreter = "gpt-live-1.1"
    static let liveTranslation = "gpt-realtime-translate"
    static let committedTranscription = "gpt-transcribe"
    static let translation = "gpt-6.2-sol"
    static let study = "gpt-6.2-sol"
    static let speech = "gpt-realtime-2.1-mini"
}

enum SpeechOutputMode: String, CaseIterable, Identifiable {
    case onDevice
    case openAI

    var id: String { rawValue }

    var title: String {
        switch self {
        case .onDevice:
            "On-Device (Fast)"
        case .openAI:
            "OpenAI (Natural)"
        }
    }
}

enum RollingAudioBuffer {
    static func recoveryAudio(_ buffer: Data, totalBytes: Int, startAudioMS: Int?, endAudioMS: Int?) -> Data? {
        let bytesPerMS = 48 // 24 kHz mono PCM16
        let endMS = totalBytes / bytesPerMS
        let bufferStartMS = max(0, endMS - buffer.count / bytesPerMS)
        let start = max(bufferStartMS, (startAudioMS ?? max(0, endMS - 4_000)) - 500)
        let end = min(endMS, (endAudioMS ?? endMS) + 500)
        guard end > start else { return nil }
        return subdata(buffer, relativeRange: ((start - bufferStartMS) * bytesPerMS)..<((end - bufferStartMS) * bytesPerMS))
    }

    static func subdata(_ data: Data, relativeRange: Range<Int>) -> Data? {
        guard relativeRange.lowerBound >= 0,
              relativeRange.upperBound <= data.count,
              !relativeRange.isEmpty
        else { return nil }

        let lowerBound = data.index(data.startIndex, offsetBy: relativeRange.lowerBound)
        let upperBound = data.index(data.startIndex, offsetBy: relativeRange.upperBound)
        return data.subdata(in: lowerBound..<upperBound)
    }
}

enum ManualTranscriptionCommitGate {
    static func canBegin(pendingBytes: Int, minimumBytes: Int, isCommitting: Bool) -> Bool {
        !isCommitting && pendingBytes >= minimumBytes
    }
}

enum ConnectionState: Equatable {
    case disconnected
    case connecting
    case listening
    case reconnecting
    case failed(String)

    var title: String {
        switch self {
        case .disconnected:
            "Disconnected"
        case .connecting:
            "Connecting"
        case .listening:
            "Listening"
        case .reconnecting:
            "Reconnecting"
        case .failed(let message):
            "Error: \(message)"
        }
    }

    var isActive: Bool {
        switch self {
        case .connecting, .listening, .reconnecting:
            true
        case .disconnected, .failed:
            false
        }
    }
}

enum ConversationMode: String, CaseIterable, Identifiable {
    case standard
    case twoPerson

    var id: String { rawValue }

    var title: String {
        switch self {
        case .standard:
            "1 Person"
        case .twoPerson:
            "2 People"
        }
    }
}

enum ConversationSide: String, CaseIterable, Identifiable, Hashable, Codable {
    case sourceSpeaker
    case targetSpeaker

    var id: String { rawValue }
}

enum TranscriptLaneKind: String, CaseIterable, Identifiable, Codable {
    case source
    case translation

    var id: String { rawValue }

    var title: String {
        switch self {
        case .source:
            "Source"
        case .translation:
            "Translation"
        }
    }
}

struct TranscriptEntry: Identifiable, Equatable, Codable {
    let id: UUID
    var createdAt: Date
    var language: LanguageOption
    var text: String
    var laneKind: TranscriptLaneKind
    var speakerSide: ConversationSide
    var isPhrase: Bool
    var isFinal: Bool
    var isUncertain: Bool
    var isTranslating: Bool
    var visibleOnBothSides: Bool

    init(
        id: UUID = UUID(),
        createdAt: Date = Date(),
        language: LanguageOption,
        text: String = "",
        laneKind: TranscriptLaneKind,
        speakerSide: ConversationSide = .sourceSpeaker,
        isPhrase: Bool = false,
        isFinal: Bool = false,
        isUncertain: Bool = false,
        isTranslating: Bool = false,
        visibleOnBothSides: Bool = false
    ) {
        self.id = id
        self.createdAt = createdAt
        self.language = language
        self.text = text
        self.laneKind = laneKind
        self.speakerSide = speakerSide
        self.isPhrase = isPhrase
        self.isFinal = isFinal
        self.isUncertain = isUncertain
        self.isTranslating = isTranslating
        self.visibleOnBothSides = visibleOnBothSides
    }

    private enum CodingKeys: String, CodingKey {
        case id, createdAt, language, text, laneKind, speakerSide
        case isPhrase, isFinal, isUncertain, isTranslating, visibleOnBothSides
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        language = try container.decode(LanguageOption.self, forKey: .language)
        text = try container.decode(String.self, forKey: .text)
        laneKind = try container.decode(TranscriptLaneKind.self, forKey: .laneKind)
        speakerSide = try container.decode(ConversationSide.self, forKey: .speakerSide)
        isPhrase = try container.decode(Bool.self, forKey: .isPhrase)
        isFinal = try container.decode(Bool.self, forKey: .isFinal)
        isUncertain = try container.decodeIfPresent(Bool.self, forKey: .isUncertain) ?? false
        isTranslating = try container.decodeIfPresent(Bool.self, forKey: .isTranslating) ?? false
        visibleOnBothSides = try container.decode(Bool.self, forKey: .visibleOnBothSides)
    }

    func isVisible(on side: ConversationSide) -> Bool {
        visibleOnBothSides || speakerSide == side
    }

    func isVisible(on side: ConversationSide, in mode: ConversationMode) -> Bool {
        if mode == .standard, isPhrase {
            return true
        }

        return isVisible(on: side)
    }

    var hasVisibleContent: Bool {
        isTranslating || !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

enum LiveSpeechOutput: Equatable, Hashable {
    case silent
    case language(String)
    case interpreter

    func plays(_ descriptor: LiveSessionDescriptor) -> Bool {
        switch self {
        case .silent: false
        case .language(let id): descriptor.kind == .translation && descriptor.targetLanguageID == id
        case .interpreter: descriptor.kind == .interpreter
        }
    }
}

enum LiveSessionKind: String, Hashable {
    case interpreter
    case transcription
    case translation
}

struct LiveSessionDescriptor: Hashable, Identifiable {
    let side: ConversationSide
    let kind: LiveSessionKind
    let sourceLanguageID: String
    let targetLanguageID: String

    var id: String {
        "\(side.rawValue)-\(kind.rawValue)-\(sourceLanguageID)-\(targetLanguageID)"
    }
}

enum LiveTopology {
    static func descriptors(
        for mode: ConversationMode,
        sourceLanguageID: String,
        targetLanguageID: String,
        interpreter: Bool = false
    ) -> [LiveSessionDescriptor] {
        var descriptors = [
            LiveSessionDescriptor(
                side: .sourceSpeaker,
                kind: .transcription,
                sourceLanguageID: sourceLanguageID,
                targetLanguageID: targetLanguageID
            )
        ]

        if interpreter {
            descriptors.append(LiveSessionDescriptor(side: .sourceSpeaker, kind: .interpreter,
                                                     sourceLanguageID: sourceLanguageID, targetLanguageID: targetLanguageID))
            return descriptors
        }

        if RealtimeTranslationCapabilities.supportsOutput(languageID: targetLanguageID) {
            descriptors.append(
                LiveSessionDescriptor(
                    side: .sourceSpeaker,
                    kind: .translation,
                    sourceLanguageID: sourceLanguageID,
                    targetLanguageID: targetLanguageID
                )
            )
        }

        if RealtimeTranslationCapabilities.supportsOutput(languageID: sourceLanguageID) {
            descriptors.append(
                LiveSessionDescriptor(
                    side: mode == .twoPerson ? .targetSpeaker : .sourceSpeaker,
                    kind: .translation,
                    sourceLanguageID: targetLanguageID,
                    targetLanguageID: sourceLanguageID
                )
            )
        }

        return descriptors
    }

    static func descriptorsToOpen(
        current: Set<LiveSessionDescriptor>,
        desired: [LiveSessionDescriptor],
        recyclesExisting: Bool = false
    ) -> [LiveSessionDescriptor] {
        if recyclesExisting {
            return desired
        }

        return desired.filter { !current.contains($0) }
    }

    static func descriptorsToClose(
        current: Set<LiveSessionDescriptor>,
        desired: [LiveSessionDescriptor],
        recyclesExisting: Bool = false
    ) -> [LiveSessionDescriptor] {
        if recyclesExisting {
            return Array(current)
        }

        let desiredSet = Set(desired)
        return current.filter { !desiredSet.contains($0) }
    }

    static func recyclesExistingSessions(for reason: String) -> Bool {
        reason == "conversation_mode_changed"
    }
}

enum RealtimeTranslationCapabilities {
    /// Output languages documented for gpt-realtime-translate. Input language is auto-detected.
    static let supportedOutputLanguageIDs: Set<String> = [
        "en", "es", "pt", "fr", "ja", "ru", "zh", "de", "ko", "hi", "id", "vi", "it"
    ]

    static func supportsOutput(languageID: String) -> Bool {
        supportedOutputLanguageIDs.contains(languageID)
    }
}

enum CanonicalTurnState: String, Codable, Equatable {
    case provisional
    case final
    case uncertain
}

struct RealtimeTranslationCandidate: Codable, Equatable {
    let targetLanguageID: String
    let text: String
    let startAudioMS: Int?
    let endAudioMS: Int?
}

struct RealtimeInputTranscriptCandidate: Codable, Equatable {
    let translatorTargetLanguageID: String
    let text: String
    let startAudioMS: Int?
    let endAudioMS: Int?
}

struct TranscriptionObservation: Identifiable, Codable, Equatable {
    let id: String
    let createdAt: Date
    let startAudioMS: Int?
    let endAudioMS: Int?
    let transcript: String
    var recoveredTranscript: String?
    let averageLogprob: Double?
    var translationCandidates: [RealtimeTranslationCandidate]
    var inputTranscriptCandidates: [RealtimeInputTranscriptCandidate]
}

// A manual commit has no server VAD timestamps. Keep its exact input-audio
// range until the server acknowledges the item ID; arrival time is not audio time.
struct ManualTranscriptionTimeline {
    private var pending: [Range<Int>] = []

    mutating func enqueue(totalBytes: Int, pendingBytes: Int, speechStartMS: Int?) {
        let bytesPerMS = 48 // 24 kHz mono PCM16
        let end = totalBytes / bytesPerMS
        let bufferStart = max(0, (totalBytes - pendingBytes) / bytesPerMS)
        let start = max(bufferStart, (speechStartMS ?? bufferStart) - 500)
        pending.append(start..<max(start, end))
    }

    mutating func acknowledge() -> Range<Int>? {
        pending.isEmpty ? nil : pending.removeFirst()
    }

    mutating func reset() { pending.removeAll() }
}

enum LiveCaptionEvidence {
    static func mutableObservationIDs(
        observations: [TranscriptionObservation], turns: [CanonicalTurn]
    ) -> Set<String> {
        var ids = Set(observations.suffix(2).map(\.id))
        // Keep an existing merged turn atomic, without reopening unrelated older turns.
        var previous: Set<String>
        repeat {
            previous = ids
            for turn in turns where !ids.isDisjoint(with: turn.observationIDs) {
                ids.formUnion(turn.observationIDs)
            }
        } while ids != previous
        return ids
    }

    static func sourceLanguage(
        for observations: [TranscriptionObservation], languages: [LanguageOption]
    ) -> String? {
        let filter = LanguageIdentityFilter()
        var detected: Set<String> = []
        for observation in observations {
            for text in [observation.transcript, observation.recoveredTranscript].compactMap({ $0 }) {
                var samples = [text]
                text.enumerateSubstrings(in: text.startIndex..<text.endIndex, options: .bySentences) {
                    sentence, _, _, _ in
                    if let sentence { samples.append(sentence) }
                }
                for sample in samples {
                    let matches = languages.filter { !filter.verdict(for: sample, expectedLanguage: $0).isRejected }
                    // Mixed/short/ambiguous evidence cannot lock a source language.
                    guard matches.count == 1 else { return nil }
                    detected.insert(matches[0].id)
                }
            }
        }
        return detected.count == 1 ? detected.first : nil
    }

    static func orient(
        _ turn: ReconciledCanonicalTurn, observations: [TranscriptionObservation],
        source: LanguageOption, target: LanguageOption, isTwoPerson: Bool
    ) -> ReconciledCanonicalTurn {
        let evidence = observations.filter { turn.observationIDs.contains($0.id) }
        let spokenLanguage = sourceLanguage(for: evidence, languages: [source, target])
        let reversed = spokenLanguage == turn.targetLanguageID && turn.sourceLanguageID != turn.targetLanguageID
        let languageID = reversed ? turn.targetLanguageID : turn.sourceLanguageID
        return ReconciledCanonicalTurn(
            observationIDs: turn.observationIDs, segmentIndex: turn.segmentIndex,
            speakerSide: isTwoPerson && languageID == target.id ? .targetSpeaker : .sourceSpeaker,
            sourceLanguageID: languageID,
            sourceText: reversed ? turn.translatedText : turn.sourceText,
            targetLanguageID: reversed ? turn.sourceLanguageID : turn.targetLanguageID,
            translatedText: reversed ? turn.sourceText : turn.translatedText,
            uncertain: turn.uncertain
        )
    }
}

struct CanonicalTurn: Identifiable, Codable, Equatable {
    let id: String
    let observationIDs: [String]
    let segmentIndex: Int
    let createdAt: Date
    let startAudioMS: Int?
    let endAudioMS: Int?
    let speakerSide: ConversationSide
    let sourceLanguageID: String
    let sourceText: String
    let targetLanguageID: String
    let translatedText: String
    let state: CanonicalTurnState
}

struct ReconciledCanonicalTurn: Codable, Equatable {
    let observationIDs: [String]
    let segmentIndex: Int
    let speakerSide: ConversationSide
    let sourceLanguageID: String
    let sourceText: String
    let targetLanguageID: String
    let translatedText: String
    let uncertain: Bool

    enum CodingKeys: String, CodingKey {
        case observationIDs = "observation_ids"
        case segmentIndex = "segment_index"
        case speakerSide = "speaker_side"
        case sourceLanguageID = "source_language"
        case sourceText = "source_text"
        case targetLanguageID = "target_language"
        case translatedText = "translated_text"
        case uncertain
    }
}

struct OpenAIReconciliationResult: Codable, Equatable {
    let turns: [ReconciledCanonicalTurn]
}

struct ListenerSeriousError: Identifiable, Equatable {
    let id = UUID()
    let message: String
}

enum ListenerErrorClassifier {
    static func isSerious(error: Error) -> Bool {
        if let openAIError = error as? OpenAIHTTPError {
            return isSerious(openAIError: openAIError)
        }

        if let realtimeError = error as? RealtimeConnectionError {
            return isSerious(realtimeError: realtimeError)
        }

        if error is AudioCaptureError {
            return true
        }

        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain {
            return false
        }

        return isSerious(message: error.localizedDescription)
    }

    static func isSerious(message: String, code: String? = nil) -> Bool {
        let haystack = "\(message) \(code ?? "")".lowercased()
        let seriousMarkers = [
            "api key",
            "authentication",
            "unauthorized",
            "forbidden",
            "permission",
            "billing",
            "credit",
            "credits",
            "concurrent",
            "concurrency",
            "connection limit",
            "insufficient_quota",
            "not enabled",
            "payment",
            "quota",
            "rate limit",
            "rate_limit",
            "invalid_api_key",
            "invalid parameter",
            "invalid value",
            "invalid_parameter",
            "invalid_request_error",
            "invalid_value",
            "model_not_found",
            "too many",
            "unknown parameter",
            "unknown_parameter",
            "unsupported model",
            "usage limit"
        ]

        return seriousMarkers.contains { haystack.contains($0) }
    }

    private static func isSerious(openAIError: OpenAIHTTPError) -> Bool {
        switch openAIError {
        case .badResponse(let status, let body):
            if [400, 401, 403, 404].contains(status) {
                return true
            }
            return isSerious(message: body)
        case .invalidResponse:
            return false
        }
    }

    private static func isSerious(realtimeError: RealtimeConnectionError) -> Bool {
        if let statusCode = realtimeError.statusCode,
           [400, 401, 403, 404, 429].contains(statusCode) {
            return true
        }

        return isSerious(
            message: realtimeError.errorDescription ?? realtimeError.underlyingDescription,
            code: realtimeError.eventType
        )
    }
}

struct LanguageOption: Identifiable, Hashable, Codable {
    let id: String
    let name: String
    let flag: String

    var displayName: String {
        "\(flag) \(name)"
    }

    var speechLocaleIdentifier: String {
        switch id {
        case "ja": "ja-JP"
        case "en": "en-US"
        case "es": "es-ES"
        case "fr": "fr-FR"
        case "de": "de-DE"
        case "ko": "ko-KR"
        case "zh": "zh-CN"
        case "pt": "pt-PT"
        case "it": "it-IT"
        case "hi": "hi-IN"
        case "ar": "ar-SA"
        case "nl": "nl-NL"
        case "pl": "pl-PL"
        default: id
        }
    }

    static let supported: [LanguageOption] = [
        .init(id: "ja", name: "Japanese", flag: "🇯🇵"),
        .init(id: "en", name: "English", flag: "🇺🇸"),
        .init(id: "es", name: "Spanish", flag: "🇪🇸"),
        .init(id: "fr", name: "French", flag: "🇫🇷"),
        .init(id: "de", name: "German", flag: "🇩🇪"),
        .init(id: "ko", name: "Korean", flag: "🇰🇷"),
        .init(id: "zh", name: "Chinese", flag: "🇨🇳"),
        .init(id: "pt", name: "Portuguese", flag: "🇵🇹"),
        .init(id: "it", name: "Italian", flag: "🇮🇹"),
        .init(id: "hi", name: "Hindi", flag: "🇮🇳"),
        .init(id: "ar", name: "Arabic", flag: "🇸🇦"),
        .init(id: "nl", name: "Dutch", flag: "🇳🇱"),
        .init(id: "pl", name: "Polish", flag: "🇵🇱")
    ]

    static func option(for id: String) -> LanguageOption {
        supported.first(where: { $0.id == id }) ?? supported[0]
    }
}

struct LanguageIdentityFilter {
    struct Verdict: Equatable {
        let isRejected: Bool
        let detectedLanguageID: String?
        let confidence: Double
        let reason: String

        static func accepted(reason: String) -> Verdict {
            Verdict(isRejected: false, detectedLanguageID: nil, confidence: 0, reason: reason)
        }

        static func rejected(detectedLanguageID: String?, confidence: Double, reason: String) -> Verdict {
            Verdict(
                isRejected: true,
                detectedLanguageID: detectedLanguageID,
                confidence: confidence,
                reason: reason
            )
        }
    }

    private struct Detection {
        let topLanguage: NLLanguage
        let topLanguageID: String
        let topScore: Double
        let expectedScore: Double
        let matchesExpected: Bool
    }

    private struct ScriptAnalysis {
        var letterCount = 0
        var latinLetterCount = 0
        var hiraganaCount = 0
        var katakanaCount = 0
        var hanCount = 0
        var hangulCount = 0
        var arabicCount = 0
        var devanagariCount = 0

        private var kanaCount: Int {
            hiraganaCount + katakanaCount
        }

        private var japaneseScriptCount: Int {
            kanaCount > 0 ? kanaCount + hanCount : 0
        }

        private var chineseScriptCount: Int {
            kanaCount == 0 ? hanCount : 0
        }

        static func analyze(_ text: String) -> ScriptAnalysis {
            var analysis = ScriptAnalysis()

            for scalar in text.unicodeScalars {
                if CharacterSet.letters.contains(scalar) {
                    analysis.letterCount += 1
                }

                let value = scalar.value
                if isLatin(value) {
                    analysis.latinLetterCount += 1
                }
                if isHiragana(value) {
                    analysis.hiraganaCount += 1
                }
                if isKatakana(value) {
                    analysis.katakanaCount += 1
                }
                if isHan(value) {
                    analysis.hanCount += 1
                }
                if isHangul(value) {
                    analysis.hangulCount += 1
                }
                if isArabic(value) {
                    analysis.arabicCount += 1
                }
                if isDevanagari(value) {
                    analysis.devanagariCount += 1
                }
            }

            return analysis
        }

        func hasExpectedScriptEvidence(for languageID: String) -> Bool {
            switch languageID {
            case "ja":
                return japaneseScriptCount > 0
            case "zh":
                return chineseScriptCount > 0
            case "ko":
                return hangulCount > 0
            case "hi":
                return devanagariCount > 0
            case "ar":
                return arabicCount > 0
            default:
                return false
            }
        }

        func dominantForeignScript(excluding languageID: String) -> (languageID: String, count: Int)? {
            var candidates: [(String, Int)] = [
                ("ja", japaneseScriptCount),
                ("zh", chineseScriptCount),
                ("ko", hangulCount),
                ("hi", devanagariCount),
                ("ar", arabicCount)
            ]

            if languageID == "ja" {
                candidates.removeAll { $0.0 == "ja" || $0.0 == "zh" }
            } else if languageID == "zh" {
                candidates.removeAll { $0.0 == "zh" }
            } else {
                candidates.removeAll { $0.0 == languageID }
            }

            guard let best = candidates.max(by: { $0.1 < $1.1 }),
                  best.1 > 0
            else {
                return nil
            }

            return (languageID: best.0, count: best.1)
        }

        private static func isLatin(_ value: UInt32) -> Bool {
            (0x0041...0x005A).contains(value)
                || (0x0061...0x007A).contains(value)
                || (0x00C0...0x024F).contains(value)
                || (0x1E00...0x1EFF).contains(value)
        }

        private static func isHiragana(_ value: UInt32) -> Bool {
            (0x3040...0x309F).contains(value)
        }

        private static func isKatakana(_ value: UInt32) -> Bool {
            (0x30A0...0x30FF).contains(value)
                || (0x31F0...0x31FF).contains(value)
        }

        private static func isHan(_ value: UInt32) -> Bool {
            (0x3400...0x4DBF).contains(value)
                || (0x4E00...0x9FFF).contains(value)
                || (0xF900...0xFAFF).contains(value)
        }

        private static func isHangul(_ value: UInt32) -> Bool {
            (0x1100...0x11FF).contains(value)
                || (0x3130...0x318F).contains(value)
                || (0xAC00...0xD7AF).contains(value)
        }

        private static func isArabic(_ value: UInt32) -> Bool {
            (0x0600...0x06FF).contains(value)
                || (0x0750...0x077F).contains(value)
                || (0x08A0...0x08FF).contains(value)
        }

        private static func isDevanagari(_ value: UInt32) -> Bool {
            (0x0900...0x097F).contains(value)
        }
    }

    private static let latinLanguageIDs: Set<String> = [
        "en", "es", "fr", "de", "pt", "it", "nl", "pl"
    ]
    private static let minimumRecognizerLetters = 5
    private static let strongRecognizerConfidence = 0.60
    private static let weakExpectedConfidence = 0.20
    private static let strongRecognizerMargin = 0.40

    func verdict(for text: String, expectedLanguage: LanguageOption) -> Verdict {
        let sample = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !sample.isEmpty else { return .accepted(reason: "empty") }

        let expectedLanguageID = expectedLanguage.id
        let analysis = ScriptAnalysis.analyze(sample)
        guard analysis.letterCount > 0 else { return .accepted(reason: "no_letters") }

        if analysis.hasExpectedScriptEvidence(for: expectedLanguageID) {
            return .accepted(reason: "expected_script")
        }

        if expectedLanguageID == "ja",
           analysis.hanCount > 0,
           analysis.latinLetterCount == 0,
           analysis.dominantForeignScript(excluding: expectedLanguageID) == nil {
            return .accepted(reason: "shared_japanese_han")
        }

        if let scriptMismatch = scriptMismatchVerdict(
            analysis: analysis,
            expectedLanguageID: expectedLanguageID
        ) {
            return scriptMismatch
        }

        if !Self.latinLanguageIDs.contains(expectedLanguageID),
           analysis.latinLetterCount == analysis.letterCount,
           analysis.letterCount < 12 {
            return .rejected(
                detectedLanguageID: "en",
                confidence: 0.5,
                reason: "short_latin_fragment"
            )
        }

        guard analysis.letterCount >= Self.minimumRecognizerLetters,
              let detection = detection(for: sample, expectedLanguageID: expectedLanguageID)
        else {
            return .accepted(reason: "too_short")
        }

        if detection.matchesExpected, detection.expectedScore > Self.weakExpectedConfidence {
            return .accepted(reason: "recognized_expected_language")
        }

        if detection.topScore >= Self.strongRecognizerConfidence,
           detection.expectedScore <= Self.weakExpectedConfidence,
           detection.topScore - detection.expectedScore >= Self.strongRecognizerMargin {
            return .rejected(
                detectedLanguageID: detection.topLanguageID,
                confidence: detection.topScore,
                reason: "recognized_other_language"
            )
        }

        return .accepted(reason: "not_confident")
    }

    private func scriptMismatchVerdict(
        analysis: ScriptAnalysis,
        expectedLanguageID: String
    ) -> Verdict? {
        if Self.latinLanguageIDs.contains(expectedLanguageID) {
            if let foreignScript = analysis.dominantForeignScript(excluding: expectedLanguageID),
               foreignScript.count >= 2,
               analysis.latinLetterCount == 0 {
                return .rejected(
                    detectedLanguageID: foreignScript.languageID,
                    confidence: 1,
                    reason: "script_mismatch"
                )
            }
            return nil
        }

        if let foreignScript = analysis.dominantForeignScript(excluding: expectedLanguageID),
           foreignScript.count >= 2,
           analysis.latinLetterCount == 0 {
            return .rejected(
                detectedLanguageID: foreignScript.languageID,
                confidence: 1,
                reason: "script_mismatch"
            )
        }

        return nil
    }

    private func detection(for sample: String, expectedLanguageID: String) -> Detection? {
        guard !sample.isEmpty else { return nil }
        guard let expectedLanguages = Self.naturalLanguages(for: expectedLanguageID) else { return nil }

        let recognizer = NLLanguageRecognizer()
        recognizer.processString(sample)
        let hypotheses = recognizer.languageHypotheses(withMaximum: 4)
        guard let top = hypotheses.max(by: { $0.value < $1.value }) else { return nil }

        let expectedScore = expectedLanguages.map { hypotheses[$0] ?? 0 }.max() ?? 0
        return Detection(
            topLanguage: top.key,
            topLanguageID: Self.languageID(for: top.key),
            topScore: top.value,
            expectedScore: expectedScore,
            matchesExpected: expectedLanguages.contains(top.key)
        )
    }

    private static func naturalLanguages(for languageID: String) -> Set<NLLanguage>? {
        switch languageID {
        case "ja":
            return [.japanese]
        case "en":
            return [.english]
        case "es":
            return [.spanish]
        case "fr":
            return [.french]
        case "de":
            return [.german]
        case "ko":
            return [.korean]
        case "zh":
            return [.simplifiedChinese, .traditionalChinese]
        case "pt":
            return [.portuguese]
        case "it":
            return [.italian]
        case "hi":
            return [.hindi]
        case "ar":
            return [.arabic]
        case "nl":
            return [.dutch]
        case "pl":
            return [.polish]
        default:
            return nil
        }
    }

    private static func languageID(for language: NLLanguage) -> String {
        switch language {
        case .simplifiedChinese, .traditionalChinese:
            return "zh"
        default:
            return language.rawValue.split(separator: "-").first.map(String.init) ?? language.rawValue
        }
    }
}

struct PhraseDirection: Identifiable, Hashable {
    let side: ConversationSide
    let source: LanguageOption
    let target: LanguageOption

    var id: String {
        "\(side.rawValue)-\(source.id)-\(target.id)"
    }

    var title: String {
        "\(source.flag) \(source.name) -> \(target.flag) \(target.name)"
    }
}

struct TranscriptTurn: Identifiable, Equatable, Codable {
    let id: UUID
    var createdAt: Date
    var sourceLanguage: LanguageOption
    var targetLanguage: LanguageOption
    var sourceText: String
    var translatedText: String
    var isPhrase: Bool
    var isFinal: Bool
    var speakerSide: ConversationSide
    var visibleOnBothSides: Bool

    init(
        id: UUID = UUID(),
        createdAt: Date = Date(),
        sourceLanguage: LanguageOption,
        targetLanguage: LanguageOption,
        sourceText: String = "",
        translatedText: String = "",
        isPhrase: Bool = false,
        isFinal: Bool = false,
        speakerSide: ConversationSide = .sourceSpeaker,
        visibleOnBothSides: Bool = false
    ) {
        self.id = id
        self.createdAt = createdAt
        self.sourceLanguage = sourceLanguage
        self.targetLanguage = targetLanguage
        self.sourceText = sourceText
        self.translatedText = translatedText
        self.isPhrase = isPhrase
        self.isFinal = isFinal
        self.speakerSide = speakerSide
        self.visibleOnBothSides = visibleOnBothSides
    }

    func isVisible(on side: ConversationSide) -> Bool {
        visibleOnBothSides || speakerSide == side
    }

    var transcriptEntries: [TranscriptEntry] {
        var entries: [TranscriptEntry] = []
        let trimmedSource = sourceText.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedTranslation = translatedText.trimmingCharacters(in: .whitespacesAndNewlines)

        if !trimmedSource.isEmpty {
            entries.append(
                TranscriptEntry(
                    createdAt: createdAt,
                    language: sourceLanguage,
                    text: sourceText,
                    laneKind: .source,
                    speakerSide: speakerSide,
                    isPhrase: isPhrase,
                    isFinal: isFinal,
                    visibleOnBothSides: visibleOnBothSides
                )
            )
        }

        if !trimmedTranslation.isEmpty {
            entries.append(
                TranscriptEntry(
                    createdAt: createdAt,
                    language: targetLanguage,
                    text: translatedText,
                    laneKind: .translation,
                    speakerSide: speakerSide,
                    isPhrase: isPhrase,
                    isFinal: isFinal,
                    visibleOnBothSides: visibleOnBothSides
                )
            )
        }

        return entries
    }
}

struct StudyChatMessage: Identifiable, Equatable {
    enum Role: String, Equatable {
        case user
        case assistant

        var label: String {
            switch self {
            case .user:
                "You"
            case .assistant:
                "Study"
            }
        }
    }

    let id: UUID
    let role: Role
    var text: String
    var isStreaming: Bool
    let createdAt: Date

    init(
        id: UUID = UUID(),
        role: Role,
        text: String,
        isStreaming: Bool = false,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.role = role
        self.text = text
        self.isStreaming = isStreaming
        self.createdAt = createdAt
    }
}

struct StudyPromptBuilder {
    static let defaultTemplate = """
    You are a concise language study tutor.

    Selected phrase:
    {{phrase}}

    Source language: {{source_language}}
    Target language: {{target_language}}

    Nearby context:
    {{context}}

    Explain the phrase for study. Include meaning, kana or romaji when relevant, kanji breakdown when relevant, grammar and usage notes, natural examples, and common mistakes. Keep it practical.
    """

    static func render(
        template: String,
        phrase: String,
        sourceLanguage: LanguageOption,
        targetLanguage: LanguageOption,
        context: String
    ) -> String {
        template
            .replacingOccurrences(of: "{{phrase}}", with: phrase)
            .replacingOccurrences(of: "{{source_language}}", with: sourceLanguage.name)
            .replacingOccurrences(of: "{{target_language}}", with: targetLanguage.name)
            .replacingOccurrences(of: "{{context}}", with: context)
    }
}

enum AudioCaptureProfile: String, Equatable {
    case measurement
    case voiceChat

    init?(configurationValue: String) {
        switch configurationValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "measurement":
            self = .measurement
        case "voicechat", "voice-chat", "voice_chat":
            self = .voiceChat
        default:
            return nil
        }
    }
}

struct LaunchConfiguration: Equatable {
    let injectedAPIKey: String?
    let audioFilePath: String?
    let audioCaptureProfile: AudioCaptureProfile
    let replayAudioFile: Bool
    let autoStartListening: Bool
    let diagnosticLogEnabled: Bool
    let smokeLogPath: String?
    let smokeLogTextEnabled: Bool
    let spokenAudioDumpDirectory: String?
    let speechDumpText: String?
    let speechTestText: String?
    let speechTestRepeatCount: Int
    let speechOutputMode: SpeechOutputMode?
    let speakerTestAudioEnabled: Bool
    let speakerTestAudioSequence: String?
    let holdTestAudioEnabled: Bool
    let holdTestDirections: String?
    let sourceLanguageID: String?
    let targetLanguageID: String?
    let conversationMode: ConversationMode?
    let conversationContext: String?
    let namesAndTerms: String?
    var duplexTestAudio: String? = nil
    var liveSpeechOverride: String? = nil
    let keychainService: String

    static func current(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        arguments: [String] = ProcessInfo.processInfo.arguments
    ) -> LaunchConfiguration {
        LaunchConfiguration(
            injectedAPIKey: value(
                named: "advanced-listener-api-key",
                environmentName: "ADVANCED_LISTENER_API_KEY",
                environment: environment,
                arguments: arguments
            ),
            audioFilePath: value(
                named: "advanced-listener-audio-file",
                environmentName: "ADVANCED_LISTENER_AUDIO_FILE",
                environment: environment,
                arguments: arguments
            ),
            audioCaptureProfile: value(
                named: "advanced-listener-audio-capture-profile",
                environmentName: "ADVANCED_LISTENER_AUDIO_CAPTURE_PROFILE",
                environment: environment,
                arguments: arguments
            ).flatMap(AudioCaptureProfile.init(configurationValue:)) ?? .voiceChat,
            replayAudioFile: flag(
                named: "advanced-listener-replay-audio",
                environmentName: "ADVANCED_LISTENER_REPLAY_AUDIO",
                environment: environment,
                arguments: arguments
            ),
            autoStartListening: flag(
                named: "advanced-listener-auto-start",
                environmentName: "ADVANCED_LISTENER_AUTO_START",
                environment: environment,
                arguments: arguments
            ),
            diagnosticLogEnabled: flag(
                named: "advanced-listener-diagnostic-log",
                environmentName: "ADVANCED_LISTENER_DIAGNOSTIC_LOG",
                environment: environment,
                arguments: arguments
            ),
            smokeLogPath: value(
                named: "advanced-listener-smoke-log",
                environmentName: "ADVANCED_LISTENER_SMOKE_LOG",
                environment: environment,
                arguments: arguments
            ),
            smokeLogTextEnabled: flag(
                named: "advanced-listener-smoke-log-text",
                environmentName: "ADVANCED_LISTENER_SMOKE_LOG_TEXT",
                environment: environment,
                arguments: arguments
            ),
            spokenAudioDumpDirectory: value(
                named: "advanced-listener-spoken-audio-dump-dir",
                environmentName: "ADVANCED_LISTENER_SPOKEN_AUDIO_DUMP_DIR",
                environment: environment,
                arguments: arguments
            ),
            speechDumpText: value(
                named: "advanced-listener-speech-dump-text",
                environmentName: "ADVANCED_LISTENER_SPEECH_DUMP_TEXT",
                environment: environment,
                arguments: arguments
            ),
            speechTestText: value(
                named: "advanced-listener-speech-test-text",
                environmentName: "ADVANCED_LISTENER_SPEECH_TEST_TEXT",
                environment: environment,
                arguments: arguments
            ),
            speechTestRepeatCount: value(
                named: "advanced-listener-speech-test-repeat-count",
                environmentName: "ADVANCED_LISTENER_SPEECH_TEST_REPEAT_COUNT",
                environment: environment,
                arguments: arguments
            ).flatMap { Int($0) }.map { min(max($0, 1), 5) } ?? 1,
            speechOutputMode: value(
                named: "advanced-listener-speech-output-mode",
                environmentName: "ADVANCED_LISTENER_SPEECH_OUTPUT_MODE",
                environment: environment,
                arguments: arguments
            ).flatMap(SpeechOutputMode.init(rawValue:)),
            speakerTestAudioEnabled: flag(
                named: "advanced-listener-speaker-test-audio",
                environmentName: "ADVANCED_LISTENER_SPEAKER_TEST_AUDIO",
                environment: environment,
                arguments: arguments
            ),
            speakerTestAudioSequence: value(
                named: "advanced-listener-speaker-test-audio-sequence",
                environmentName: "ADVANCED_LISTENER_SPEAKER_TEST_AUDIO_SEQUENCE",
                environment: environment,
                arguments: arguments
            ),
            holdTestAudioEnabled: flag(
                named: "advanced-listener-hold-test-audio",
                environmentName: "ADVANCED_LISTENER_HOLD_TEST_AUDIO",
                environment: environment,
                arguments: arguments
            ),
            holdTestDirections: value(
                named: "advanced-listener-hold-test-directions",
                environmentName: "ADVANCED_LISTENER_HOLD_TEST_DIRECTIONS",
                environment: environment,
                arguments: arguments
            ),
            sourceLanguageID: value(
                named: "advanced-listener-source-language",
                environmentName: "ADVANCED_LISTENER_SOURCE_LANGUAGE",
                environment: environment,
                arguments: arguments
            ),
            targetLanguageID: value(
                named: "advanced-listener-target-language",
                environmentName: "ADVANCED_LISTENER_TARGET_LANGUAGE",
                environment: environment,
                arguments: arguments
            ),
            conversationMode: value(
                named: "advanced-listener-conversation-mode",
                environmentName: "ADVANCED_LISTENER_CONVERSATION_MODE",
                environment: environment,
                arguments: arguments
            ).flatMap(ConversationMode.init(rawValue:)),
            conversationContext: value(
                named: "advanced-listener-conversation-context",
                environmentName: "ADVANCED_LISTENER_CONVERSATION_CONTEXT",
                environment: environment,
                arguments: arguments
            ),
            namesAndTerms: value(
                named: "advanced-listener-names-terms",
                environmentName: "ADVANCED_LISTENER_NAMES_TERMS",
                environment: environment,
                arguments: arguments
            ),
            duplexTestAudio: value(named: "advanced-listener-duplex-test-audio",
                                   environmentName: "ADVANCED_LISTENER_DUPLEX_TEST_AUDIO",
                                   environment: environment, arguments: arguments),
            liveSpeechOverride: value(named: "advanced-listener-live-speech",
                                      environmentName: "ADVANCED_LISTENER_LIVE_SPEECH",
                                      environment: environment, arguments: arguments),
            keychainService: value(
                named: "advanced-listener-keychain-service",
                environmentName: "ADVANCED_LISTENER_KEYCHAIN_SERVICE",
                environment: environment,
                arguments: arguments
            ) ?? KeychainStore.defaultService
        )
    }

    func resolvedAudioFileURL(fileManager: FileManager = .default) -> URL? {
        guard let audioFilePath, !audioFilePath.isEmpty else { return nil }

        let directURL = URL(fileURLWithPath: audioFilePath)
        if audioFilePath.hasPrefix("/"), fileManager.fileExists(atPath: directURL.path) {
            return directURL
        }

        if let documentsURL = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first {
            let documentURL = documentsURL.appendingPathComponent(audioFilePath)
            if fileManager.fileExists(atPath: documentURL.path) {
                return documentURL
            }
        }

        let pathURL = URL(fileURLWithPath: audioFilePath)
        let resourceName = pathURL.deletingPathExtension().lastPathComponent
        let resourceExtension = pathURL.pathExtension
        if let bundleURL = Bundle.main.url(
            forResource: resourceName,
            withExtension: resourceExtension.isEmpty ? nil : resourceExtension
        ) {
            return bundleURL
        }

        return nil
    }

    private static func value(
        named argumentName: String,
        environmentName: String,
        environment: [String: String],
        arguments: [String]
    ) -> String? {
        if let value = environment[environmentName], !value.isEmpty {
            return value
        }

        let prefix = "--\(argumentName)="
        if let argument = arguments.first(where: { $0.hasPrefix(prefix) }) {
            return String(argument.dropFirst(prefix.count))
        }

        if let index = arguments.firstIndex(of: "--\(argumentName)"), index + 1 < arguments.count {
            let value = arguments[index + 1]
            return value.hasPrefix("--") ? nil : value
        }

        return nil
    }

    private static func flag(
        named argumentName: String,
        environmentName: String,
        environment: [String: String],
        arguments: [String]
    ) -> Bool {
        if let rawValue = environment[environmentName] {
            return ["1", "true", "yes", "on"].contains(rawValue.lowercased())
        }

        return arguments.contains("--\(argumentName)")
    }
}

final class DiagnosticLogger: @unchecked Sendable {
    static let disabled = DiagnosticLogger(printsImportantEvents: false, logPath: nil)

    private let printsImportantEvents: Bool
    private let logURL: URL?
    private let maxRecentLineCount = 200
    private let queue = DispatchQueue(label: "com.rtsoft.AdvancedListener.diagnostics")
    private var recentLines: [String] = []

    convenience init(configuration: LaunchConfiguration) {
        self.init(
            printsImportantEvents: configuration.diagnosticLogEnabled,
            logPath: configuration.smokeLogPath
        )
    }

    private init(printsImportantEvents: Bool, logPath: String?) {
        self.printsImportantEvents = printsImportantEvents
        self.logURL = Self.url(from: logPath)

        if let directoryURL = logURL?.deletingLastPathComponent() {
            try? FileManager.default.createDirectory(
                at: directoryURL,
                withIntermediateDirectories: true
            )
        }
    }

    func event(_ name: String, fields: [String: String] = [:]) {
        var record: [String: Any] = [
            "timestamp": Date().timeIntervalSince1970,
            "event": name
        ]

        for key in fields.keys.sorted() {
            record[key] = fields[key]
        }

        guard let data = try? JSONSerialization.data(withJSONObject: record),
              let line = String(data: data, encoding: .utf8)
        else {
            return
        }

        let isImportant = Self.isImportantEvent(name)
        if isImportant {
            queue.sync {
                recentLines.append(line)
                if recentLines.count > maxRecentLineCount {
                    recentLines.removeFirst(recentLines.count - maxRecentLineCount)
                }
            }
        }

        if printsImportantEvents, isImportant {
            print(line)
        }

        guard let logURL else { return }
        let output = data + Data("\n".utf8)
        queue.sync {
            if !FileManager.default.fileExists(atPath: logURL.path) {
                FileManager.default.createFile(atPath: logURL.path, contents: nil)
            }

            guard let handle = try? FileHandle(forWritingTo: logURL) else { return }
            handle.seekToEndOfFile()
            handle.write(output)
            try? handle.close()
        }
    }

    func recentLogLines(limit: Int = 200) -> [String] {
        queue.sync {
            Array(recentLines.suffix(limit))
        }
    }

    private static func url(from path: String?) -> URL? {
        guard let path, !path.isEmpty else { return nil }

        if path == "~" {
            return URL(fileURLWithPath: NSHomeDirectory())
        }

        if path.hasPrefix("~/") {
            return URL(fileURLWithPath: NSHomeDirectory())
                .appendingPathComponent(String(path.dropFirst(2)))
        }

        return URL(fileURLWithPath: path)
    }

    private static func isImportantEvent(_ name: String) -> Bool {
        if name.contains("error") ||
            name.contains("failed") ||
            name.contains("timeout") ||
            name.contains("dropped") {
            return true
        }

        if name.hasPrefix("listen.reconnect.") ||
            name.hasPrefix("listen.session.") {
            return true
        }

        let exactEvents: Set<String> = [
            "audio.engine.restarted",
            "audio.input.restart_attempt",
            "audio.input.restart_succeeded",
            "audio.input.stalled",
            "audio.session.interruption",
            "audio.session.media_services_lost",
            "audio.session.media_services_reset",
            "audio.session.route_changed",
            "audio.input.completed",
            "audio.input.started",
            "audio.input.starting",
            "connection.failed",
            "hold_test.audio.completed",
            "hold_test.audio.direction_completed",
            "hold_test.audio.direction_started",
            "hold_test.audio.played",
            "hold_test.audio.started",
            "launch.configuration",
            "listen.background.continues",
            "listen.background.stopping",
            "listen.started",
            "listen.starting",
            "listen.stopped",
            "listen.stopping",
            "live.language.mismatch_warning",
            "live.session.closed",
            "live.stream.ended",
            "live.transcription.transcript.first",
            "phrase.clients.ready",
            "phrase.started",
            "realtime.connect.ready",
            "realtime.connect.start",
            "realtime.disconnect",
            "speech.audio.played",
            "speech.cancelled",
            "speech.completed",
            "speech.skipped",
            "speech.started"
        ]

        return exactEvents.contains(name)
    }
}
