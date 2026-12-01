import Foundation

@MainActor
final class AppSettings: ObservableObject {
    @Published var sourceLanguageID: String {
        didSet { defaults.set(sourceLanguageID, forKey: Keys.sourceLanguageID) }
    }

    @Published var targetLanguageID: String {
        didSet { defaults.set(targetLanguageID, forKey: Keys.targetLanguageID) }
    }

    @Published var studyPromptTemplate: String {
        didSet { defaults.set(studyPromptTemplate, forKey: Keys.studyPromptTemplate) }
    }

    @Published var conversationContext: String {
        didSet {
            let bounded = String(conversationContext.prefix(4_000))
            if bounded != conversationContext { conversationContext = bounded; return }
            defaults.set(conversationContext, forKey: Keys.conversationContext)
        }
    }

    @Published var namesAndTerms: String {
        didSet {
            let bounded = String(namesAndTerms.prefix(4_000))
            if bounded != namesAndTerms { namesAndTerms = bounded; return }
            defaults.set(namesAndTerms, forKey: Keys.namesAndTerms)
        }
    }

    @Published var ttsVoice: String {
        didSet { defaults.set(ttsVoice, forKey: Keys.ttsVoice) }
    }

    @Published var speechOutputMode: SpeechOutputMode {
        didSet { defaults.set(speechOutputMode.rawValue, forKey: Keys.speechOutputMode) }
    }

    @Published private(set) var ttsSpeed: Double

    @Published var studyModel: String {
        didSet { defaults.set(OpenAIModels.study, forKey: Keys.studyModel) }
    }

    @Published var conversationMode: ConversationMode {
        didSet { defaults.set(conversationMode.rawValue, forKey: Keys.conversationMode) }
    }

    @Published var backgroundListeningEnabled: Bool {
        didSet { defaults.set(backgroundListeningEnabled, forKey: Keys.backgroundListeningEnabled) }
    }

    @Published var conversationLoggingEnabled: Bool {
        didSet { defaults.set(conversationLoggingEnabled, forKey: Keys.conversationLoggingEnabled) }
    }

    @Published private(set) var spokenOutputGain: Double

    @Published private(set) var transcriptFontSize: Double

    @Published private(set) var transcriptLaneSplitRatio: Double
    @Published private var transcriptLaneSplitRatios: [ConversationSide: Double]

    private let defaults: UserDefaults

    var sourceLanguage: LanguageOption {
        LanguageOption.option(for: sourceLanguageID)
    }

    var targetLanguage: LanguageOption {
        LanguageOption.option(for: targetLanguageID)
    }

    var sourceSpeakerPhraseDirection: PhraseDirection {
        PhraseDirection(side: .sourceSpeaker, source: targetLanguage, target: sourceLanguage)
    }

    var targetSpeakerPhraseDirection: PhraseDirection {
        PhraseDirection(side: .targetSpeaker, source: sourceLanguage, target: targetLanguage)
    }

    var phraseDirections: [PhraseDirection] {
        [
            targetSpeakerPhraseDirection,
            sourceSpeakerPhraseDirection
        ]
    }

    var transcriptionKeywords: [String] {
        namesAndTerms
            .components(separatedBy: CharacterSet(charactersIn: ",\n"))
            .map { term in
                term
                    .replacingOccurrences(of: "<", with: "")
                    .replacingOccurrences(of: ">", with: "")
                    .replacingOccurrences(of: "\r", with: " ")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }
            .filter { !$0.isEmpty }
            .prefix(50)
            .map { String($0.prefix(80)) }
    }

    init(defaults: UserDefaults = .standard, launchConfiguration: LaunchConfiguration? = nil) {
        self.defaults = defaults
        sourceLanguageID = Self.validLanguageOverride(launchConfiguration?.sourceLanguageID) ??
            defaults.string(forKey: Keys.sourceLanguageID) ?? "ja"
        targetLanguageID = Self.validLanguageOverride(launchConfiguration?.targetLanguageID) ??
            defaults.string(forKey: Keys.targetLanguageID) ?? "en"
        studyPromptTemplate = defaults.string(forKey: Keys.studyPromptTemplate) ?? StudyPromptBuilder.defaultTemplate
        conversationContext = String(
            (launchConfiguration?.conversationContext ??
             defaults.string(forKey: Keys.conversationContext) ?? "").prefix(4_000)
        )
        namesAndTerms = String(
            (launchConfiguration?.namesAndTerms ??
             defaults.string(forKey: Keys.namesAndTerms) ?? "").prefix(4_000)
        )
        ttsVoice = defaults.string(forKey: Keys.ttsVoice) ?? "coral"
        speechOutputMode = launchConfiguration?.speechOutputMode ?? SpeechOutputMode(
            rawValue: defaults.string(forKey: Keys.speechOutputMode) ?? ""
        ) ?? .onDevice
        ttsSpeed = Self.clampedTTSSpeed(defaults.object(forKey: Keys.ttsSpeed) as? Double ?? 1.0)
        let storedStudyModel = defaults.string(forKey: Keys.studyModel)
        studyModel = storedStudyModel == "gpt-5.6-sol" ? OpenAIModels.study : (storedStudyModel ?? OpenAIModels.study)
        if storedStudyModel == "gpt-5.6-sol" { defaults.set(OpenAIModels.study, forKey: Keys.studyModel) }
        let storedMode = defaults.string(forKey: Keys.conversationMode)
        conversationMode = launchConfiguration?.conversationMode ?? ConversationMode(rawValue: storedMode ?? "") ?? .standard
        backgroundListeningEnabled = defaults.object(forKey: Keys.backgroundListeningEnabled) as? Bool ?? false
        conversationLoggingEnabled = defaults.object(forKey: Keys.conversationLoggingEnabled) as? Bool ?? true
        spokenOutputGain = Self.clampedGain(defaults.object(forKey: Keys.spokenOutputGain) as? Double ?? 3.0)
        transcriptFontSize = Self.clampedTranscriptFontSize(defaults.object(forKey: Keys.transcriptFontSize) as? Double ?? 17.0)
        let legacySplitRatio = Self.clampedTranscriptLaneSplitRatio(
            defaults.object(forKey: Keys.transcriptLaneSplitRatio) as? Double ?? 0.5
        )
        transcriptLaneSplitRatio = legacySplitRatio
        transcriptLaneSplitRatios = Dictionary(
            uniqueKeysWithValues: ConversationSide.allCases.map { side in
                (
                    side,
                    Self.storedTranscriptLaneSplitRatio(
                        for: side,
                        defaults: defaults,
                        defaultValue: legacySplitRatio
                    )
                )
            }
        )
    }

    func swapLanguages() {
        let oldSource = sourceLanguageID
        sourceLanguageID = targetLanguageID
        targetLanguageID = oldSource
    }

    func setTTSSpeed(_ value: Double) {
        ttsSpeed = Self.clampedTTSSpeed(value)
        defaults.set(ttsSpeed, forKey: Keys.ttsSpeed)
    }

    func setSpokenOutputGain(_ value: Double) {
        spokenOutputGain = Self.clampedGain(value)
        defaults.set(spokenOutputGain, forKey: Keys.spokenOutputGain)
    }

    func setTranscriptFontSize(_ value: Double) {
        transcriptFontSize = Self.clampedTranscriptFontSize(value)
        defaults.set(transcriptFontSize, forKey: Keys.transcriptFontSize)
    }

    func setTranscriptLaneSplitRatio(_ value: Double) {
        let clampedValue = Self.clampedTranscriptLaneSplitRatio(value)
        transcriptLaneSplitRatio = clampedValue
        defaults.set(transcriptLaneSplitRatio, forKey: Keys.transcriptLaneSplitRatio)
        for side in ConversationSide.allCases {
            transcriptLaneSplitRatios[side] = clampedValue
            defaults.set(clampedValue, forKey: Keys.transcriptLaneSplitRatio(for: side))
        }
    }

    func transcriptLaneSplitRatio(for side: ConversationSide) -> Double {
        transcriptLaneSplitRatios[side] ?? transcriptLaneSplitRatio
    }

    func setTranscriptLaneSplitRatio(_ value: Double, for side: ConversationSide) {
        let clampedValue = Self.clampedTranscriptLaneSplitRatio(value)
        transcriptLaneSplitRatios[side] = clampedValue
        defaults.set(clampedValue, forKey: Keys.transcriptLaneSplitRatio(for: side))
    }

    static func clampedGain(_ value: Double) -> Double {
        min(max(value, 1.0), 5.0)
    }

    static func clampedTTSSpeed(_ value: Double) -> Double {
        min(max(value, 0.25), 4.0)
    }

    static func clampedTranscriptFontSize(_ value: Double) -> Double {
        min(max(value, 14.0), 30.0)
    }

    static func clampedTranscriptLaneSplitRatio(_ value: Double) -> Double {
        min(max(value, 0.02), 0.98)
    }

    private static func validLanguageOverride(_ rawValue: String?) -> String? {
        guard let rawValue else { return nil }
        let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              LanguageOption.supported.contains(where: { $0.id == trimmed })
        else {
            return nil
        }
        return trimmed
    }

    private static func storedTranscriptLaneSplitRatio(
        for side: ConversationSide,
        defaults: UserDefaults,
        defaultValue: Double
    ) -> Double {
        Self.clampedTranscriptLaneSplitRatio(
            defaults.object(forKey: Keys.transcriptLaneSplitRatio(for: side)) as? Double ?? defaultValue
        )
    }
}

private enum Keys {
    static let sourceLanguageID = "sourceLanguageID"
    static let targetLanguageID = "targetLanguageID"
    static let studyPromptTemplate = "studyPromptTemplate"
    static let conversationContext = "conversationContext"
    static let namesAndTerms = "namesAndTerms"
    static let ttsVoice = "ttsVoice"
    static let speechOutputMode = "speechOutputMode"
    static let ttsSpeed = "ttsSpeed"
    static let studyModel = "studyModel"
    static let conversationMode = "conversationMode"
    static let transcriptLaneSplitRatio = "transcriptLaneSplitRatio"
    static func transcriptLaneSplitRatio(for side: ConversationSide) -> String {
        "transcriptLaneSplitRatio.\(side.rawValue)"
    }
    static let backgroundListeningEnabled = "backgroundListeningEnabled"
    static let conversationLoggingEnabled = "conversationLoggingEnabled"
    static let spokenOutputGain = "spokenOutputGain"
    static let transcriptFontSize = "transcriptFontSize"
}
