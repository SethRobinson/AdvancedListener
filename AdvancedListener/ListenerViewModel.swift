import AVFAudio
import Foundation

private struct LiveSession {
    let descriptor: LiveSessionDescriptor
    let client: OpenAIRealtimeClient
    let receiveTask: Task<Void, Never>
    let sessionID: UUID
}

private struct SpeakerTestAudioClip {
    let resourceName: String
    let languageID: String
    var quality: String? = nil

    static let twoPersonSmokeSequence = [
        SpeakerTestAudioClip(resourceName: "dialog-en-01-clean", languageID: "en", quality: "clean"),
        SpeakerTestAudioClip(resourceName: "dialog-ja-01-clean", languageID: "ja", quality: "clean"),
        SpeakerTestAudioClip(resourceName: "dialog-en-02-clean", languageID: "en", quality: "clean")
    ]

    static let twoPersonEnglishJapaneseKnownSequence = [
        SpeakerTestAudioClip(resourceName: "dialog-en-01-clean", languageID: "en", quality: "clean"),
        SpeakerTestAudioClip(resourceName: "dialog-ja-01-clean", languageID: "ja", quality: "clean"),
        SpeakerTestAudioClip(resourceName: "dialog-en-02-clean", languageID: "en", quality: "clean")
    ]

    static let twoPersonJapaneseEnglishKnownSequence = [
        SpeakerTestAudioClip(resourceName: "dialog-ja-01-clean", languageID: "ja", quality: "clean"),
        SpeakerTestAudioClip(resourceName: "dialog-en-01-clean", languageID: "en", quality: "clean"),
        SpeakerTestAudioClip(resourceName: "dialog-ja-02-clean", languageID: "ja", quality: "clean")
    ]

    static let onePersonJapanesePoorSequence = [
        SpeakerTestAudioClip(resourceName: "japanese-tv-1", languageID: "ja"),
        SpeakerTestAudioClip(resourceName: "japanese-tv-2", languageID: "ja"),
        SpeakerTestAudioClip(resourceName: "japanese-tv-3", languageID: "ja"),
        SpeakerTestAudioClip(resourceName: "japanese-tv-4", languageID: "ja"),
        SpeakerTestAudioClip(resourceName: "japanese-tv-5", languageID: "ja"),
        SpeakerTestAudioClip(resourceName: "japanese-tv-6", languageID: "ja")
    ]

    private static let variedQualities = ["clean", "room", "noisy"]

    static func twoPersonVariedLongSequence(firstLanguageID: String, quality rawQuality: String?) -> [SpeakerTestAudioClip] {
        let qualityPattern: [String]
        switch rawQuality?.lowercased() {
        case "clean":
            qualityPattern = ["clean"]
        case "room":
            qualityPattern = ["room"]
        case "noisy":
            qualityPattern = ["noisy"]
        default:
            qualityPattern = variedQualities
        }

        let firstIsEnglish = firstLanguageID == "en"
        return (0..<20).flatMap { pairIndex in
            let firstClip = variedClip(
                languageID: firstIsEnglish ? "en" : "ja",
                sentenceIndex: pairIndex + 1,
                quality: qualityPattern[(pairIndex * 2) % qualityPattern.count]
            )
            let secondClip = variedClip(
                languageID: firstIsEnglish ? "ja" : "en",
                sentenceIndex: pairIndex + 1,
                quality: qualityPattern[(pairIndex * 2 + 1) % qualityPattern.count]
            )
            return [firstClip, secondClip]
        }
    }

    private static func variedClip(
        languageID: String,
        sentenceIndex: Int,
        quality: String
    ) -> SpeakerTestAudioClip {
        let sentence = String(format: "%02d", sentenceIndex)
        return SpeakerTestAudioClip(
            resourceName: "dialog-\(languageID)-\(sentence)-\(quality)",
            languageID: languageID,
            quality: quality
        )
    }

    static func sequence(named rawName: String?) -> (name: String, clips: [SpeakerTestAudioClip]) {
        let name = rawName?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch name {
        case "japanese-poor", "one-person-japanese-poor", "onepersonjapanesepoor":
            return ("one-person-japanese-poor", onePersonJapanesePoorSequence)
        case "two-person-en-ja", "twopersonenja":
            return ("two-person-en-ja", twoPersonEnglishJapaneseKnownSequence)
        case "two-person-ja-en", "twopersonjaen":
            return ("two-person-ja-en", twoPersonJapaneseEnglishKnownSequence)
        case "two-person-en-ja-long", "two-person-en-ja-long-mixed", "twopersonenjalong":
            return ("two-person-en-ja-long", twoPersonVariedLongSequence(firstLanguageID: "en", quality: nil))
        case "two-person-en-ja-long-clean":
            return ("two-person-en-ja-long-clean", twoPersonVariedLongSequence(firstLanguageID: "en", quality: "clean"))
        case "two-person-en-ja-long-room":
            return ("two-person-en-ja-long-room", twoPersonVariedLongSequence(firstLanguageID: "en", quality: "room"))
        case "two-person-en-ja-long-noisy":
            return ("two-person-en-ja-long-noisy", twoPersonVariedLongSequence(firstLanguageID: "en", quality: "noisy"))
        case "two-person-ja-en-long", "two-person-ja-en-long-mixed", "twopersonjaenlong":
            return ("two-person-ja-en-long", twoPersonVariedLongSequence(firstLanguageID: "ja", quality: nil))
        case "two-person-ja-en-long-clean":
            return ("two-person-ja-en-long-clean", twoPersonVariedLongSequence(firstLanguageID: "ja", quality: "clean"))
        case "two-person-ja-en-long-room":
            return ("two-person-ja-en-long-room", twoPersonVariedLongSequence(firstLanguageID: "ja", quality: "room"))
        case "two-person-ja-en-long-noisy":
            return ("two-person-ja-en-long-noisy", twoPersonVariedLongSequence(firstLanguageID: "ja", quality: "noisy"))
        default:
            return ("two-person-smoke", twoPersonSmokeSequence)
        }
    }
}

private struct TimedTranslationDelta {
    let descriptor: LiveSessionDescriptor
    let text: String
    let elapsedMS: Int?
    let receivedAt: Date
}

private struct HoldTestAudioStep {
    let directionName: String
    let direction: PhraseDirection
    let clip: SpeakerTestAudioClip
}

private enum PhraseAudioRoutingError: LocalizedError {
    case missingRealtimeClient

    var errorDescription: String? {
        "Phrase audio could not be sent because the realtime client was not ready."
    }
}

enum SpeechActivityPhase: Equatable {
    case generating
    case playing
}

struct SpeechActivity: Equatable {
    let entryID: UUID?
    let phase: SpeechActivityPhase
}

@MainActor
final class ListenerViewModel: ObservableObject {
    @Published var apiKeyDraft = ""
    @Published private(set) var hasAPIKey = false
    @Published private(set) var connectionState: ConnectionState = .disconnected
    @Published private(set) var entries: [TranscriptEntry] = []
    @Published private(set) var phrasePreviewEntries: [TranscriptEntry] = []
    @Published private(set) var transcriptRevision = 0
    @Published private(set) var isPhraseRecording = false
    @Published private(set) var inputAudioLevel = 0.0
    @Published private(set) var sideConnectionStates: [ConversationSide: ConnectionState] = [
        .sourceSpeaker: .disconnected,
        .targetSpeaker: .disconnected
    ]
    @Published var isShowingSettings = false
    @Published var isShowingAbout = false
    @Published var isShowingLog = false
    @Published var isShowingConversationLogs = false
    @Published var isShowingStudy = false
    @Published var seriousError: ListenerSeriousError?
    @Published private(set) var diagnosticLogText = ""
    @Published private(set) var conversationLogSessions: [ConversationLogSession] = []
    @Published private(set) var studyTitle = "Study"
    @Published private(set) var studyOutput = ""
    @Published private(set) var studyMessages: [StudyChatMessage] = []
    @Published private(set) var studyStatusText = ""
    @Published private(set) var isStudyStreaming = false
    @Published private(set) var speechActivity: SpeechActivity?

    @Published private(set) var interpreterMuted = false
    @Published private(set) var liveSpeechOutput: LiveSpeechOutput = .silent
    private lazy var liveOutputPlayer = (audioInput as? AudioCaptureEngine)?.liveOutput ?? PCMPlayer()
    let settings: AppSettings

    private let keychain: KeychainStore
    private let launchConfiguration: LaunchConfiguration
    private let audioInput: any AudioChunkSource
    private let diagnostics: DiagnosticLogger
    private let conversationLogStore: ConversationLogStore
    private let dateProvider: () -> Date
    private let httpService = OpenAIHTTPService()
    private let player: PCMPlayer
    private let systemSpeechSynthesizer = SystemSpeechSynthesizer()
    private let languageIdentityFilter = LanguageIdentityFilter()

    #if DEBUG
    private var duplexTestPCM = Data()
    private var duplexTestOffset = 0
    #endif
    private var configurationTask: Task<Void, Never>?
    private var liveSessions: [LiveSessionDescriptor: LiveSession] = [:]
    private var drainingLiveSessionIDs: Set<UUID> = []
    private var phraseTranscriptionClient: OpenAIRealtimeClient?
    private var phraseRealtimeTranslationClient: OpenAIRealtimeClient?
    private var phraseTranslationTask: Task<Void, Never>?
    private var translationReconnectTasks: [LiveSessionDescriptor: Task<Void, Never>] = [:]
    private var liveSourceEntryIDsByItemID: [String: UUID] = [:]
    private var liveProvisionalSidesByItemID: [String: ConversationSide] = [:]
    private var liveAudioStartMSByItemID: [String: Int] = [:]
    private var liveAudioEndMSByItemID: [String: Int] = [:]
    private var liveLogprobsByItemID: [String: [Double]] = [:]
    private var liveFirstTranscriptLogged: Set<LiveSessionDescriptor> = []
    private var phraseDirection: PhraseDirection?
    private var phraseSessionID: UUID?
    private var pendingPhraseAudioChunks: [Data] = []
    private var pendingPhraseAudioByteCount = 0
    private var phraseClientsReady = false
    private var isFlushingPendingPhraseAudio = false
    private var phraseTranscriptionCompleted = false
    private var phraseTranslationCompleted = false
    private var phraseReceivedTranscriptionText = false
    private var phraseReceivedTranslationText = false
    private var phraseLastRealtimeActivity = Date.distantPast
    private var phraseLastTranslationTextActivity = Date.distantPast
    private var phraseRealtimeTranslationFrameBuffer = Data()
    private var phraseRealtimeTranslatedAudio = Data()
    private var liveAudioSuppressionReasons: [String: Int] = [:]
    private var isAudioInputPausedForSpokenPlayback = false
    private var shouldStopAudioWhenPhraseEnds = false
    private var phraseReceiveTasks: [Task<Void, Never>] = []
    private var reconnectTask: Task<Void, Never>?
    private var liveHealthMonitorTask: Task<Void, Never>?
    private var speakerTestAudioTask: Task<Void, Never>?
    private var speakerTestAudioCompletedAt: Date?
    private var holdTestAudioTask: Task<Void, Never>?
    private var phraseFinishTask: Task<Void, Never>?
    private var speechTask: Task<Void, Never>?
    private var speechTestTask: Task<Void, Never>?
    private var speechRequestID: UUID?
    private var studyTask: Task<Void, Never>?
    private var studyRequestMessages: [OpenAIResponseInputMessage] = []
    private var conversationLogSaveTask: Task<Void, Never>?
    private var activeConversationLogSession: ConversationLogSession?
    private var retainedConversationLogEntryIDs: Set<UUID> = []
    private var isLiveInputFinished = false
    private var reconnectAttempt = 0
    private var liveAudioChunkCount = 0
    private var liveAudioByteCount = 0
    private var lastLiveAudioChunkLogAt = Date.distantPast
    private var lastLiveAudioChunkReceivedAt = Date.distantPast
    private var lastLiveAudioInputRestartAt = Date.distantPast
    private var liveTranslationFrameBuffers: [LiveSessionDescriptor: Data] = [:]
    private var timedTranslationDeltas: [TimedTranslationDelta] = []
    private var timedTranslationInputDeltas: [TimedTranslationDelta] = []
    private var transcriptionObservations: [TranscriptionObservation] = []
    private var canonicalTurns: [CanonicalTurn] = []
    private var canonicalEntryIDs: Set<UUID> = []
    private var canonicalSourceEntryIDs: [String: UUID] = [:]
    private var canonicalTranslationEntryIDs: [String: UUID] = [:]
    private var pendingTranslationEntryIDsByObservationID: [String: UUID] = [:]
    private var reconciliationTask: Task<Void, Never>?
    private var reconciliationEvidenceRevision = 0
    private var lastAppliedReconciliationRevision = 0
    private var reconciliationTriggerRevision = 0
    private var lastStartedReconciliationTriggerRevision = 0
    private var reconciliationFollowupPending = false
    private var reconciliationEvidenceArrivedDuringRequest = false
    private var recoveryAudioBuffer = Data()
    private var recoveryRequestedObservationIDs: Set<String> = []
    private var recoveryPendingObservationIDs: Set<String> = []
    private var totalLiveAudioBytes = 0
    private var liveTranscriptionUsesManualTurnDetection = true
    private var manualTranscriptionTimeline = ManualTranscriptionTimeline()
    private var manualTranscriptionSpeechStartMS: Int?
    private var manualTranscriptionPendingByteCount = 0
    private var manualTranscriptionCommitInFlight = false
    private var manualTranscriptionSpeechStartedAt: Date?
    private var manualTranscriptionLastSpeechAt: Date?
    private var manualTranscriptionLastTranslationActivityAt: Date?
    private var manualTranscriptionSpeechChunkCount = 0
    private var manualTranscriptionSpeechByteCount = 0
    private var manualTranscriptionRecentSpeechAt: [Date] = []

    private static let phraseClientReadyTimeoutNanoseconds: UInt64 = 5_000_000_000
    private static let phraseFinishPollNanoseconds: UInt64 = 100_000_000
    private static let phraseMinimumFinalizationNanoseconds: UInt64 = 1_200_000_000
    private static let phraseFinalizationIdleNanoseconds: UInt64 = 1_000_000_000
    private static let phraseFinalizationTimeoutNanoseconds: UInt64 = 8_000_000_000
    private static let maxPendingPhraseAudioBytes = Int(PCMConverter.targetSampleRate) * MemoryLayout<Int16>.size * 15
    private static let maxReconnectDelayNanoseconds: UInt64 = 8_000_000_000
    private static let liveHealthMonitorIntervalNanoseconds: UInt64 = 2_000_000_000
    private static let liveAudioInputStallTimeout: TimeInterval = 8
    private static let liveAudioInputRestartCooldown: TimeInterval = 20
    private static let realtimeTranslationFrameBytes = Int(PCMConverter.targetSampleRate) *
        MemoryLayout<Int16>.size / 5
    private static let recoveryAudioByteLimit = Int(PCMConverter.targetSampleRate) *
        MemoryLayout<Int16>.size * 15
    private static let manualTranscriptionVoiceChatSpeechLevelThreshold = 0.012
    private static let manualTranscriptionMeasurementSpeechLevelThreshold = 0.08
    private static let manualTranscriptionSilenceCommitDelay: TimeInterval = 0.75
    private static let manualTranscriptionTranslationIdleCommitDelay: TimeInterval = 0.75
    private static let manualTranscriptionMaximumTranslationHold: TimeInterval = 0.95
    private static let manualTranscriptionMinimumSpeechDuration: TimeInterval = 0.2
    private static let manualTranscriptionMaximumSegmentDuration: TimeInterval = 12
    private static let manualTranscriptionIdleFlushDuration: TimeInterval = 10
    private static let manualTranscriptionMinimumCommitBytes = Int(PCMConverter.targetSampleRate) *
        MemoryLayout<Int16>.size / 10

    init(
        settings: AppSettings,
        launchConfiguration: LaunchConfiguration = .current(),
        audioInput: (any AudioChunkSource)? = nil,
        conversationLogStore: ConversationLogStore = ConversationLogStore(),
        dateProvider: @escaping () -> Date = Date.init
    ) {
        self.settings = settings
        self.launchConfiguration = launchConfiguration
        self.player = PCMPlayer(captureProfile: launchConfiguration.audioCaptureProfile)
        let diagnostics = DiagnosticLogger(configuration: launchConfiguration)
        self.keychain = KeychainStore(service: launchConfiguration.keychainService)
        self.audioInput = audioInput ?? AudioChunkSourceFactory.make(
            configuration: launchConfiguration,
            diagnostics: diagnostics
        )
        self.conversationLogStore = conversationLogStore
        self.diagnostics = diagnostics
        self.dateProvider = dateProvider
        diagnostics.event("launch.configuration", fields: [
            "audio_file": launchConfiguration.audioFilePath ?? "",
            "audio_capture_profile": launchConfiguration.audioCaptureProfile.rawValue,
            "auto_start": "\(launchConfiguration.autoStartListening)",
            "diagnostic_log": "\(launchConfiguration.diagnosticLogEnabled)",
            "has_injected_api_key": "\(launchConfiguration.injectedAPIKey?.isEmpty == false)",
            "hold_test_audio": "\(launchConfiguration.holdTestAudioEnabled)",
            "hold_test_directions": launchConfiguration.holdTestDirections ?? "",
            "replay_audio_file": "\(launchConfiguration.replayAudioFile)",
            "speaker_test_audio": "\(launchConfiguration.speakerTestAudioEnabled)",
            "speaker_test_audio_sequence": launchConfiguration.speakerTestAudioSequence ?? "",
            "speech_dump_text_length": "\(launchConfiguration.speechDumpText?.count ?? 0)",
            "speech_output_mode": settings.speechOutputMode.rawValue,
            "speech_test_repeat_count": "\(launchConfiguration.speechTestRepeatCount)",
            "speech_test_text_length": "\(launchConfiguration.speechTestText?.count ?? 0)",
            "spoken_audio_dump_dir": launchConfiguration.spokenAudioDumpDirectory ?? "",
            "smoke_log": launchConfiguration.smokeLogPath ?? "",
            "smoke_log_text": "\(launchConfiguration.smokeLogTextEnabled)"
        ])
        if let output = launchConfiguration.liveSpeechOverride {
            setLiveSpeechOutput(output == "interpreter" ? .interpreter : .language(output))
        }
        installInjectedAPIKeyIfNeeded()
        refreshAPIKeyState()
        refreshConversationLogs()

        runSpeechDumpIfNeeded()
        scheduleHoldTestAudioIfNeeded()

        if launchConfiguration.autoStartListening {
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 350_000_000)
                self?.startListening()
            }
        }
    }

    func refreshAPIKeyState() {
        hasAPIKey = currentAPIKey() != nil
    }

    func saveAPIKey() {
        let trimmed = apiKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        do {
            try keychain.saveAPIKey(trimmed)
            apiKeyDraft = ""
            hasAPIKey = true
        } catch {
            failConnection(error.localizedDescription)
        }
    }

    func deleteAPIKey() {
        do {
            try keychain.deleteAPIKey()
            hasAPIKey = false
            apiKeyDraft = ""
        } catch {
            failConnection(error.localizedDescription)
        }
    }

    func startListening() {
        guard drainingLiveSessionIDs.isEmpty else {
            diagnostics.event("listen.start.skipped", fields: ["reason": "sessions_draining"])
            return
        }
        guard !connectionState.isActive else {
            diagnostics.event("listen.start.skipped", fields: ["reason": "already_active"])
            return
        }
        guard let apiKey = currentAPIKey() else {
            diagnostics.event("listen.start.skipped", fields: ["reason": "missing_api_key"])
            hasAPIKey = false
            return
        }

        diagnostics.event("listen.starting", fields: [
            "conversation_mode": settings.conversationMode.rawValue,
            "source_language": settings.sourceLanguageID,
            "target_language": settings.targetLanguageID,
            "transcription_model": OpenAIModels.liveTranscription,
            "live_translation_model": liveSpeechOutput == .interpreter ? OpenAIModels.interpreter : OpenAIModels.liveTranslation,
            "reconciliation_model": OpenAIModels.translation,
            "context_length": "\(settings.conversationContext.count)",
            "keyword_count": "\(settings.transcriptionKeywords.count)"
        ])
        connectionState = .connecting
        markDesiredSides(.connecting)
        reconnectAttempt = 0
        isLiveInputFinished = false
        #if DEBUG
        duplexTestOffset = 0
        duplexTestPCM = Data()
        #endif
        liveAudioChunkCount = 0
        liveAudioByteCount = 0
        totalLiveAudioBytes = 0
        lastLiveAudioChunkLogAt = Date.distantPast
        lastLiveAudioChunkReceivedAt = dateProvider()
        lastLiveAudioInputRestartAt = Date.distantPast
        isAudioInputPausedForSpokenPlayback = false
        resetLiveSessionState()
        reconnectTask?.cancel()
        reconnectTask = nil
        stopLiveHealthMonitor()
        speakerTestAudioTask?.cancel()
        speakerTestAudioTask = nil
        speakerTestAudioCompletedAt = nil

        configureListening(apiKey: apiKey, reason: "start")
    }

    func stopListening() {
        stopListening(resetState: true)
    }

    private func stopListening(resetState: Bool) {
        diagnostics.event("listen.stopping", fields: ["reset_state": "\(resetState)"])
        configurationTask?.cancel()
        configurationTask = nil
        isLiveInputFinished = true
        interpreterMuted = false
        liveOutputPlayer.stopLive()
        finishLivePhrases(reason: "stop_listening")
        captureConversationLogSnapshot(debounced: false)
        reconnectTask?.cancel()
        reconnectTask = nil
        stopLiveHealthMonitor()
        speakerTestAudioTask?.cancel()
        speakerTestAudioTask = nil
        speakerTestAudioCompletedAt = nil
        speechTestTask?.cancel()
        speechTestTask = nil
        holdTestAudioTask?.cancel()
        holdTestAudioTask = nil
        phraseFinishTask?.cancel()
        phraseFinishTask = nil

        for task in phraseReceiveTasks {
            task.cancel()
        }
        phraseReceiveTasks.removeAll()
        phraseTranslationTask?.cancel()
        phraseTranslationTask = nil
        for task in translationReconnectTasks.values { task.cancel() }
        translationReconnectTasks.removeAll()

        let sessionsToDisconnect = Array(liveSessions.values)
        drainingLiveSessionIDs.formUnion(sessionsToDisconnect.map(\.sessionID))
        let finalTranslationFrames = liveTranslationFrameBuffers
        let finalManualTranscriptionBytes = manualTranscriptionPendingByteCount
        let manualTranscriptionCommitWasInFlight = manualTranscriptionCommitInFlight
        let hadFinalSpeech = manualTranscriptionSpeechChunkCount > 0
        if hadFinalSpeech, !manualTranscriptionCommitWasInFlight {
            manualTranscriptionTimeline.enqueue(totalBytes: totalLiveAudioBytes,
                pendingBytes: finalManualTranscriptionBytes, speechStartMS: manualTranscriptionSpeechStartMS)
        }
        let phraseClientToDisconnect = phraseTranscriptionClient
        let phraseTranslatorToDisconnect = phraseRealtimeTranslationClient
        resetManualTranscriptionBoundaryState()
        Task {
            for session in sessionsToDisconnect {
                if session.descriptor.kind != .transcription {
                    if var trailing = finalTranslationFrames[session.descriptor], !trailing.isEmpty {
                        trailing.append(Data(repeating: 0, count: Self.realtimeTranslationFrameBytes - trailing.count))
                        try? await session.client.sendAudio(trailing)
                    }
                    await session.client.finishInput()
                } else if self.liveTranscriptionUsesManualTurnDetection,
                          !manualTranscriptionCommitWasInFlight, hadFinalSpeech,
                          finalManualTranscriptionBytes >= Self.manualTranscriptionMinimumCommitBytes {
                    await session.client.finishInput()
                }
            }
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            for session in sessionsToDisconnect {
                await session.client.disconnect()
            }
            await phraseClientToDisconnect?.disconnect()
            await phraseTranslatorToDisconnect?.disconnect()
            await MainActor.run {
                self.drainingLiveSessionIDs.subtract(sessionsToDisconnect.map(\.sessionID))
                self.scheduleReconciliation()
            }
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            await MainActor.run {
                self.captureConversationLogSnapshot(debounced: false)
                self.diagnostics.event("listen.sessions.drained")
            }
        }

        liveSessions.removeAll()
        phraseTranscriptionClient = nil
        phraseRealtimeTranslationClient = nil
        liveTranslationFrameBuffers.removeAll()
        recoveryAudioBuffer.removeAll(keepingCapacity: false)
        phraseSessionID = nil
        phraseDirection = nil
        phrasePreviewEntries.removeAll()
        isPhraseRecording = false
        pendingPhraseAudioChunks.removeAll()
        pendingPhraseAudioByteCount = 0
        phraseClientsReady = false
        isFlushingPendingPhraseAudio = false
        phraseTranscriptionCompleted = false
        phraseTranslationCompleted = false
        phraseReceivedTranscriptionText = false
        phraseReceivedTranslationText = false
        phraseLastRealtimeActivity = Date.distantPast
        phraseLastTranslationTextActivity = Date.distantPast
        phraseRealtimeTranslationFrameBuffer.removeAll(keepingCapacity: false)
        phraseRealtimeTranslatedAudio.removeAll(keepingCapacity: false)
        liveAudioChunkCount = 0
        liveAudioByteCount = 0
        lastLiveAudioChunkLogAt = Date.distantPast
        lastLiveAudioChunkReceivedAt = Date.distantPast
        lastLiveAudioInputRestartAt = Date.distantPast
        clearLiveAudioSuppression()
        audioInput.stop()
        isAudioInputPausedForSpokenPlayback = false
        if resetState {
            connectionState = .disconnected
        }
        resetSideConnectionStates(to: resetState ? .disconnected : connectionState)
        diagnostics.event("listen.stopped", fields: ["reset_state": "\(resetState)"])
    }

    func startPhrase(_ direction: PhraseDirection) {
        if phraseSessionID != nil || isPhraseRecording {
            interruptPhrase(reason: "new_hold_started")
        }
        guard let apiKey = currentAPIKey() else {
            hasAPIKey = false
            return
        }

        suppressLiveAudio(reason: "phrase")
        finishLivePhrases(reason: "hold_phrase_started")
        let sessionID = UUID()
        phraseSessionID = sessionID
        isPhraseRecording = true
        pendingPhraseAudioChunks.removeAll()
        pendingPhraseAudioByteCount = 0
        phraseClientsReady = false
        isFlushingPendingPhraseAudio = false
        phraseTranscriptionCompleted = false
        phraseTranslationCompleted = false
        phraseReceivedTranscriptionText = false
        phraseReceivedTranslationText = false
        phraseLastRealtimeActivity = Date()
        phraseLastTranslationTextActivity = Date.distantPast
        phraseRealtimeTranslationFrameBuffer.removeAll(keepingCapacity: false)
        phraseRealtimeTranslatedAudio.removeAll(keepingCapacity: false)
        phraseDirection = direction
        phrasePreviewEntries.removeAll()
        phraseTranslationTask?.cancel()
        phraseTranslationTask = nil
        bumpTranscriptRevision()

        let phraseTranscriber = OpenAIRealtimeClient(
            apiKey: apiKey,
            mode: .transcription(
                RealtimeTranscriptionConfiguration(
                    model: OpenAIModels.committedTranscription,
                    languages: [direction.source.id],
                    prompt: settings.conversationContext,
                    keywords: settings.transcriptionKeywords,
                    manualTurnDetection: true,
                    delay: nil,
                    includeLogprobs: false,
                    noiseReduction: "near_field"
                )
            ),
            diagnostics: diagnostics
        )
        phraseTranscriptionClient = phraseTranscriber
        let phraseTranslator: OpenAIRealtimeClient?
        if RealtimeTranslationCapabilities.supportsOutput(languageID: direction.target.id) {
            phraseTranslator = OpenAIRealtimeClient(
                apiKey: apiKey,
                mode: .translation(
                    model: OpenAIModels.liveTranslation,
                    targetLanguageID: direction.target.id
                ),
                diagnostics: diagnostics
            )
        } else {
            phraseTranslator = nil
            diagnostics.event("phrase.translation.fallback", fields: [
                "reason": "unsupported_output_language",
                "target_language": direction.target.id
            ])
        }
        phraseRealtimeTranslationClient = phraseTranslator

        if !audioInput.isRunning {
            shouldStopAudioWhenPhraseEnds = true
            do {
                try startAudioInput()
            } catch {
                handlePhraseConnectionFailure(error)
                return
            }
        } else {
            shouldStopAudioWhenPhraseEnds = !connectionState.isActive
        }

        diagnostics.event("phrase.started", fields: [
            "side": direction.side.rawValue,
            "source_language": direction.source.id,
            "target_language": direction.target.id
        ])

        Task { @MainActor [weak self] in
            guard let self, self.phraseSessionID == sessionID else { return }
            do {
                let transcriptionStream = try await phraseTranscriber.connect()
                guard self.phraseSessionID == sessionID else {
                    await phraseTranscriber.disconnect()
                    return
                }
                phraseReceiveTasks.append(Task { await consumePhraseTranscription(from: transcriptionStream, sessionID: sessionID) })
                if let phraseTranslator {
                    do {
                        let translationStream = try await phraseTranslator.connect()
                        guard self.phraseSessionID == sessionID else {
                            await phraseTranslator.disconnect()
                            return
                        }
                        self.phraseReceiveTasks.append(
                            Task {
                                await self.consumePhraseRealtimeTranslation(
                                    from: translationStream,
                                    sessionID: sessionID
                                )
                            }
                        )
                    } catch {
                        self.phraseRealtimeTranslationClient = nil
                        self.diagnostics.event("phrase.translation.fallback", fields: [
                            "error": error.localizedDescription,
                            "reason": "translator_connect_failed"
                        ])
                    }
                }
                phraseClientsReady = true
                diagnostics.event("phrase.clients.ready", fields: [
                    "pending_audio_bytes": "\(pendingPhraseAudioByteCount)",
                    "pending_audio_chunks": "\(pendingPhraseAudioChunks.count)",
                    "recording": "\(isPhraseRecording)"
                ])
                try await flushPendingPhraseAudio(sessionID: sessionID)
            } catch {
                handlePhraseConnectionFailure(error)
            }
        }
    }

    func stopPhrase() {
        guard isPhraseRecording, let sessionID = phraseSessionID else { return }
        isPhraseRecording = false

        phraseFinishTask?.cancel()
        phraseFinishTask = Task { @MainActor [weak self] in
            guard let self, self.phraseSessionID == sessionID else { return }
            guard await self.waitForPhraseClientsReady(sessionID: sessionID) else {
                self.diagnostics.event("phrase.finish.skipped", fields: [
                    "reason": "clients_not_ready"
                ])
                await self.endPhrasePlayback(sessionID: sessionID)
                return
            }
            do {
                try await self.flushPendingPhraseAudio(sessionID: sessionID)
            } catch {
                self.handlePhraseConnectionFailure(error)
                return
            }
            await self.phraseTranscriptionClient?.finishInput()
            if let translator = self.phraseRealtimeTranslationClient {
                if !self.phraseRealtimeTranslationFrameBuffer.isEmpty {
                    self.phraseRealtimeTranslationFrameBuffer.append(
                        Data(
                            repeating: 0,
                            count: Self.realtimeTranslationFrameBytes - self.phraseRealtimeTranslationFrameBuffer.count
                        )
                    )
                    try? await translator.sendAudio(self.phraseRealtimeTranslationFrameBuffer)
                    self.phraseRealtimeTranslationFrameBuffer.removeAll(keepingCapacity: false)
                }
                await translator.finishInput()
            }
            await self.waitForPhraseFinalization(sessionID: sessionID)
            await self.endPhrasePlayback(sessionID: sessionID)
        }
    }

    func speak(_ text: String, language: LanguageOption? = nil, entryID: UUID? = nil) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            diagnostics.event("speech.skipped", fields: ["reason": "empty_text"])
            return
        }

        let outputMode = settings.speechOutputMode
        let apiKey = currentAPIKey()
        guard outputMode != .openAI || apiKey != nil else {
            diagnostics.event("speech.skipped", fields: ["reason": "missing_api_key"])
            hasAPIKey = false
            return
        }

        speechTask?.cancel()
        player.stop()
        systemSpeechSynthesizer.stop()

        let requestID = UUID()
        let voice = settings.ttsVoice
        let speed = settings.ttsSpeed
        let spokenLanguage = language ?? settings.targetLanguage
        speechRequestID = requestID
        speechActivity = SpeechActivity(entryID: entryID, phase: .generating)
        diagnostics.event("speech.started", fields: [
            "language": spokenLanguage.id,
            "provider": outputMode.rawValue,
            "request_id": requestID.uuidString,
            "text_length": "\(trimmed.count)"
        ])

        speechTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                if self.speechRequestID == requestID {
                    self.speechRequestID = nil
                    self.speechTask = nil
                    self.speechActivity = nil
                }
            }

            do {
                let provider = try await speakText(
                    trimmed,
                    language: spokenLanguage,
                    requestedMode: outputMode,
                    apiKey: apiKey,
                    voice: voice,
                    speed: speed,
                    entryID: entryID,
                    eventName: "speech.audio.played",
                    suppressesLiveInputDuringPlayback: true
                )
                diagnostics.event("speech.completed", fields: [
                    "provider": provider.rawValue,
                    "request_id": requestID.uuidString
                ])
            } catch is CancellationError {
                diagnostics.event("speech.cancelled", fields: [
                    "request_id": requestID.uuidString
                ])
            } catch {
                let isSerious = ListenerErrorClassifier.isSerious(error: error)
                diagnostics.event("speech.failed", fields: [
                    "error": error.localizedDescription,
                    "request_id": requestID.uuidString,
                    "serious": "\(isSerious)"
                ])
                if isSerious {
                    failConnection(error.localizedDescription, serious: true)
                }
            }
        }
    }

    func study(_ text: String, context: String, sourceLanguage: LanguageOption, targetLanguage: LanguageOption) {
        let phrase = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !phrase.isEmpty, let apiKey = currentAPIKey() else { return }

        studyTask?.cancel()
        studyTitle = phrase
        studyOutput = ""
        studyMessages = [
            StudyChatMessage(role: .user, text: phrase)
        ]
        studyStatusText = "Preparing study session..."
        isShowingStudy = true

        let prompt = StudyPromptBuilder.render(
            template: settings.studyPromptTemplate,
            phrase: phrase,
            sourceLanguage: sourceLanguage,
            targetLanguage: targetLanguage,
            context: context
        )
        studyRequestMessages = [
            OpenAIResponseInputMessage(role: .user, content: prompt)
        ]

        streamStudyAssistantResponse(apiKey: apiKey)
    }

    func sendStudyFollowUp(_ text: String) {
        let question = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty else { return }
        guard !isStudyStreaming else { return }
        guard let apiKey = currentAPIKey() else {
            hasAPIKey = false
            return
        }

        studyMessages.append(StudyChatMessage(role: .user, text: question))
        studyRequestMessages.append(OpenAIResponseInputMessage(role: .user, content: question))
        streamStudyAssistantResponse(apiKey: apiKey)
    }

    func closeStudy() {
        studyTask?.cancel()
        studyTask = nil
        isStudyStreaming = false
        studyStatusText = studyMessages.isEmpty ? "" : "Ready"
        isShowingStudy = false
    }

    private func streamStudyAssistantResponse(apiKey: String) {
        studyTask?.cancel()

        let assistantID = UUID()
        let requestMessages = studyRequestMessages
        let model = settings.studyModel

        studyMessages.append(
            StudyChatMessage(id: assistantID, role: .assistant, text: "", isStreaming: true)
        )
        studyOutput = ""
        studyStatusText = "Connecting to \(model)..."
        isStudyStreaming = true

        studyTask = Task {
            var responseText = ""
            do {
                let stream = await httpService.studyStream(
                    messages: requestMessages,
                    apiKey: apiKey,
                    model: model
                )
                var didReceiveDelta = false
                for try await delta in stream {
                    try Task.checkCancellation()
                    if !didReceiveDelta {
                        didReceiveDelta = true
                        studyStatusText = "Streaming answer..."
                    }
                    responseText += delta
                    guard updateStudyAssistantMessage(id: assistantID, text: responseText, isStreaming: true) else { return }
                }
            } catch is CancellationError {
                guard updateStudyAssistantMessage(id: assistantID, text: responseText, isStreaming: false) else { return }
                isStudyStreaming = false
                studyStatusText = responseText.isEmpty ? "Cancelled" : "Ready"
                return
            } catch {
                diagnostics.event("study.error", fields: ["error": error.localizedDescription])
                let message = responseText.isEmpty
                    ? "Error: \(error.localizedDescription)"
                    : "\(responseText)\n\nError: \(error.localizedDescription)"
                guard updateStudyAssistantMessage(id: assistantID, text: message, isStreaming: false) else { return }
                studyStatusText = "Study request failed"
                if ListenerErrorClassifier.isSerious(error: error) {
                    failConnection(error.localizedDescription, serious: true)
                }
                isStudyStreaming = false
                return
            }

            if responseText.isEmpty {
                responseText = "No response was returned."
                guard updateStudyAssistantMessage(id: assistantID, text: responseText, isStreaming: false) else { return }
            } else {
                guard updateStudyAssistantMessage(id: assistantID, text: responseText, isStreaming: false) else { return }
            }
            studyRequestMessages.append(OpenAIResponseInputMessage(role: .assistant, content: responseText))
            studyStatusText = "Ready for follow-up"
            isStudyStreaming = false
        }
    }

    @discardableResult
    private func updateStudyAssistantMessage(id: UUID, text: String, isStreaming: Bool) -> Bool {
        guard let index = studyMessages.firstIndex(where: { $0.id == id }) else { return false }
        var messages = studyMessages
        messages[index].text = text
        messages[index].isStreaming = isStreaming
        studyMessages = messages
        studyOutput = text
        return true
    }

    func clearTranscript() {
        captureConversationLogSnapshot(debounced: false)
        entries.removeAll()
        resetLiveSessionState()
        phrasePreviewEntries.removeAll()
        phraseDirection = nil
        activeConversationLogSession = nil
        retainedConversationLogEntryIDs.removeAll()
        bumpTranscriptRevision()
    }

    func showDiagnosticsLog() {
        refreshDiagnosticLog()
        isShowingLog = true
    }

    func showSystemLogs() {
        showDiagnosticsLog()
    }

    func refreshDiagnosticLog() {
        diagnosticLogText = diagnostics.recentLogLines(limit: 200).joined(separator: "\n")
    }

    func showConversationLogs() {
        refreshConversationLogs()
        isShowingConversationLogs = true
    }

    func refreshConversationLogs() {
        do {
            conversationLogSessions = try conversationLogStore.loadSessions()
        } catch {
            diagnostics.event("conversation_logs.load_failed", fields: [
                "error": error.localizedDescription
            ])
        }
    }

    func loadConversationLogSession(id: UUID) -> ConversationLogSession? {
        do {
            return try conversationLogStore.loadSession(id: id)
        } catch {
            diagnostics.event("conversation_logs.load_session_failed", fields: [
                "error": error.localizedDescription,
                "id": id.uuidString
            ])
            return nil
        }
    }

    func deleteConversationLogSessions(ids: Set<UUID>) {
        do {
            try conversationLogStore.deleteSessions(ids: ids)
            if let activeID = activeConversationLogSession?.id, ids.contains(activeID) {
                activeConversationLogSession = nil
            }
            refreshConversationLogs()
        } catch {
            diagnostics.event("conversation_logs.delete_failed", fields: [
                "error": error.localizedDescription
            ])
        }
    }

    func handleScenePhase(isForeground: Bool) {
        guard !isForeground, connectionState.isActive else { return }

        if settings.backgroundListeningEnabled {
            diagnostics.event("listen.background.continues", fields: [
                "background_mode": "true"
            ])
            return
        }

        diagnostics.event("listen.background.stopping", fields: [
            "background_mode": "false"
        ])
        stopListening(resetState: true)
    }

    func dismissSeriousError() {
        seriousError = nil
    }

    func toggleInterpreterMute() {
        guard liveSpeechOutput == .interpreter else { return }
        interpreterMuted.toggle()
        liveOutputPlayer.stopLive()
    }

    func setLiveSpeechOutput(_ output: LiveSpeechOutput) {
        guard liveSpeechOutput != output else { return }
        if case .language(let id) = output {
            guard [settings.sourceLanguageID, settings.targetLanguageID].contains(id),
                  RealtimeTranslationCapabilities.supportsOutput(languageID: id) else { return }
        }
        if output == .interpreter && settings.sourceLanguageID == settings.targetLanguageID { return }
        let changesTopology = liveSpeechOutput == .interpreter || output == .interpreter
        liveOutputPlayer.stopLive()
        interpreterMuted = false
        liveSpeechOutput = output
        if changesTopology, connectionState.isActive, !isLiveInputFinished {
            liveConfigurationChanged(reason: "spoken_output_changed")
        }
    }

    func setConversationMode(_ mode: ConversationMode) {
        guard settings.conversationMode != mode else { return }
        settings.conversationMode = mode
        diagnostics.event("conversation.mode.changed", fields: ["mode": mode.rawValue])
        liveConfigurationChanged(reason: "conversation_mode_changed")
    }

    func setSourceLanguage(_ languageID: String) {
        guard !isPhraseRecording, settings.sourceLanguageID != languageID else { return }
        settings.sourceLanguageID = languageID
        liveConfigurationChanged(reason: "source_language_changed")
    }

    func setTargetLanguage(_ languageID: String) {
        guard !isPhraseRecording, settings.targetLanguageID != languageID else { return }
        settings.targetLanguageID = languageID
        liveConfigurationChanged(reason: "target_language_changed")
    }

    func swapLanguages() {
        guard !isPhraseRecording else { return }
        settings.swapLanguages()
        diagnostics.event("languages.swapped", fields: [
            "source_language": settings.sourceLanguageID,
            "target_language": settings.targetLanguageID
        ])
        liveConfigurationChanged(reason: "languages_swapped")
    }

    func connectionState(for side: ConversationSide) -> ConnectionState {
        sideConnectionStates[side] ?? .disconnected
    }

    func entries(for side: ConversationSide, laneKind: TranscriptLaneKind) -> [TranscriptEntry] {
        entries.filter {
            $0.laneKind == laneKind &&
            $0.isVisible(on: side, in: settings.conversationMode) &&
            $0.hasVisibleContent
        }
    }

    func phrasePreviewEntries(for side: ConversationSide, laneKind: TranscriptLaneKind) -> [TranscriptEntry] {
        phrasePreviewEntries.filter {
            $0.laneKind == laneKind &&
            $0.isVisible(on: side, in: settings.conversationMode) &&
            $0.hasVisibleContent
        }
    }

    func counterpartLanguage(for entry: TranscriptEntry) -> LanguageOption {
        if entry.language.id == settings.sourceLanguageID {
            return settings.targetLanguage
        }
        return settings.sourceLanguage
    }

    func contextText(for entry: TranscriptEntry) -> String {
        let oppositeLane: TranscriptLaneKind = entry.laneKind == .source ? .translation : .source
        return entries
            .filter {
                $0.id != entry.id &&
                $0.laneKind == oppositeLane &&
                $0.isFinal &&
                $0.isVisible(on: entry.speakerSide) &&
                !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }
            .min {
                abs($0.createdAt.timeIntervalSince(entry.createdAt)) <
                    abs($1.createdAt.timeIntervalSince(entry.createdAt))
            }?
            .text ?? ""
    }

    private func startAudioInput() throws {
        let sourceKind = launchConfiguration.audioFilePath == nil ? "microphone" : "file"
        diagnostics.event("audio.input.starting", fields: [
            "source": sourceKind,
            "audio_file": launchConfiguration.audioFilePath ?? ""
        ])

        #if DEBUG
        if let file = launchConfiguration.duplexTestAudio, duplexTestOffset == 0, duplexTestPCM.isEmpty {
            let documents = try FileManager.default.url(for: .documentDirectory, in: .userDomainMask,
                                                        appropriateFor: nil, create: false)
            duplexTestPCM = try FileAudioChunkSource.loadPCM16(from: documents.appendingPathComponent(file))
        }
        #endif
        try audioInput.start(
            handler: { [weak self] audioData in
                Task { @MainActor [weak self] in
                    await self?.routeAudio(audioData)
                }
            },
            completion: { [weak self] in
                Task { @MainActor [weak self] in
                    self?.audioInputCompleted()
                }
            },
            failure: { [weak self] message in
                Task { @MainActor [weak self] in
                    self?.audioInputFailed(message)
                }
            }
        )

        lastLiveAudioChunkReceivedAt = dateProvider()
        diagnostics.event("audio.input.started", fields: [
            "source": sourceKind
        ])
    }

    private func audioInputCompleted() {
        diagnostics.event("audio.input.completed")

        if isPhraseRecording {
            stopPhrase()
            return
        }

        isLiveInputFinished = true
        Task { @MainActor [weak self] in
            await self?.finishLiveInputSessions()
        }
    }

    private func finishLiveInputSessions() async {
        for session in liveSessions.values {
            if session.descriptor.kind != .transcription {
                if var trailing = liveTranslationFrameBuffers[session.descriptor], !trailing.isEmpty {
                    trailing.append(Data(repeating: 0, count: Self.realtimeTranslationFrameBytes - trailing.count))
                    do {
                        try await session.client.sendAudio(trailing)
                    } catch {
                        diagnostics.event("live.translation.trailing_frame_failed", fields: [
                            "error": error.localizedDescription,
                            "side": session.descriptor.side.rawValue
                        ])
                    }
                    liveTranslationFrameBuffers[session.descriptor] = Data()
                }
                await session.client.finishInput()
                diagnostics.event("live.translation.close_sent", fields: [
                    "side": session.descriptor.side.rawValue,
                    "target_language": session.descriptor.targetLanguageID
                ])
            } else if liveTranscriptionUsesManualTurnDetection {
                try? await commitManualTranscriptionInput(reason: "input_completed")
            }
        }
    }

    private func audioInputFailed(_ message: String) {
        diagnostics.event("audio.input.failed", fields: ["error": message])
        failConnection(message, serious: true)
        stopListening(resetState: false)
    }

    private func failConnection(_ message: String, serious: Bool = false) {
        diagnostics.event("connection.failed", fields: [
            "error": message,
            "serious": "\(serious)"
        ])
        connectionState = .failed(message)
        resetSideConnectionStates(to: .failed(message))
        if serious {
            seriousError = ListenerSeriousError(message: message)
            refreshDiagnosticLog()
        }
    }

    private func routeAudio(_ microphoneData: Data) async {
        var audioData = microphoneData
        #if DEBUG
        // Mix the known source digitally. Only translated playback reaches the physical
        // speaker, so any copy of that speech in the microphone is real acoustic echo.
        if duplexTestOffset < duplexTestPCM.count {
            let count = min(audioData.count, duplexTestPCM.count - duplexTestOffset) / 2
            audioData.withUnsafeMutableBytes { (dst: UnsafeMutableRawBufferPointer) in
                duplexTestPCM.withUnsafeBytes { (src: UnsafeRawBufferPointer) in
                    for i in 0..<count {
                        let sample = src.loadUnaligned(fromByteOffset: duplexTestOffset + 2*i, as: Int16.self)
                        let mic = dst.loadUnaligned(fromByteOffset: 2*i, as: Int16.self)
                        dst.storeBytes(of: Int16(clamping: Int(mic) + Int(sample)), toByteOffset: 2*i, as: Int16.self)
                    }
                }
            }
            duplexTestOffset += count * 2
            if duplexTestOffset == duplexTestPCM.count {
                diagnostics.event("live.speech.fixture_finished")
                duplexTestPCM = Data()
            }
        }
        #endif
        lastLiveAudioChunkReceivedAt = dateProvider()
        inputAudioLevel = PCMConverter.normalizedRMSLevel(fromPCM16: audioData)
        logLiveAudioChunk(audioData)

        if !liveSessions.isEmpty {
            var liveError: Error?
            do {
                let liveAudio = isLiveAudioSuppressed
                    ? Data(repeating: 0, count: audioData.count)
                    : audioData
                try await routeLiveTranscriptionAudio(liveAudio)
            } catch {
                liveError = error
            }

            if let liveError {
                handleLiveConnectionFailure(liveError, reason: "send_audio")
            }
        }

        guard isPhraseRecording, phraseSessionID != nil else { return }

        do {
            if phraseClientsReady && !isFlushingPendingPhraseAudio {
                try await sendPhraseAudio(audioData)
            } else {
                bufferPendingPhraseAudio(audioData)
            }
        } catch {
            if phraseSessionID != nil {
                handlePhraseConnectionFailure(error)
            }
        }
    }

    private func routeLiveTranscriptionAudio(_ audioData: Data) async throws {
        let transcriptionSessions = liveTranscriptionSessions()
        let translationSessions = liveSessions.values.filter { $0.descriptor.kind != .transcription }

        var outgoing: [(LiveSession, Data)] = transcriptionSessions.map { ($0, audioData) }
        for session in translationSessions {
            var buffer = liveTranslationFrameBuffers[session.descriptor] ?? Data()
            buffer.append(audioData)
            while buffer.count >= Self.realtimeTranslationFrameBytes {
                outgoing.append((session, Data(buffer.prefix(Self.realtimeTranslationFrameBytes))))
                buffer.removeFirst(Self.realtimeTranslationFrameBytes)
            }
            liveTranslationFrameBuffers[session.descriptor] = buffer
        }
        for (session, chunk) in outgoing {
            do {
                try await session.client.sendAudio(chunk)
            } catch {
                if liveSessions[session.descriptor]?.sessionID == session.sessionID { throw error }
            }
        }

        totalLiveAudioBytes += audioData.count
        recoveryAudioBuffer.append(audioData)
        if recoveryAudioBuffer.count > Self.recoveryAudioByteLimit {
            recoveryAudioBuffer.removeFirst(recoveryAudioBuffer.count - Self.recoveryAudioByteLimit)
        }

        if liveTranscriptionUsesManualTurnDetection, !transcriptionSessions.isEmpty {
            try await updateManualTranscriptionBoundary(with: audioData)
        }
    }

    private func updateManualTranscriptionBoundary(with audioData: Data) async throws {
        manualTranscriptionPendingByteCount += audioData.count
        let now = dateProvider()
        let threshold = launchConfiguration.audioCaptureProfile == .measurement
            ? Self.manualTranscriptionMeasurementSpeechLevelThreshold
            : Self.manualTranscriptionVoiceChatSpeechLevelThreshold
        let isSpeech = inputAudioLevel >= threshold
        manualTranscriptionRecentSpeechAt.removeAll {
            now.timeIntervalSince($0) > Self.manualTranscriptionSilenceCommitDelay
        }

        if isSpeech {
            if manualTranscriptionSpeechStartedAt == nil {
                manualTranscriptionSpeechStartedAt = now
                manualTranscriptionSpeechStartMS = (totalLiveAudioBytes - audioData.count) / 48
                diagnostics.event("live.transcription.fallback_speech_started", fields: [
                    "input_level": String(format: "%.4f", inputAudioLevel),
                    "speech_threshold": String(format: "%.4f", threshold)
                ])
            }
            manualTranscriptionRecentSpeechAt.append(now)
            if manualTranscriptionRecentSpeechAt.count >= 2 {
                // A single above-threshold chunk is commonly a speaker tail or room-noise spike.
                // Only sustained activity resets the end-of-turn silence clock.
                manualTranscriptionLastSpeechAt = now
            }
            manualTranscriptionSpeechChunkCount += 1
            manualTranscriptionSpeechByteCount += audioData.count
        }

        let bytesPerSecond = Int(PCMConverter.targetSampleRate) * MemoryLayout<Int16>.size
        let bufferedDuration = TimeInterval(manualTranscriptionPendingByteCount) / TimeInterval(bytesPerSecond)
        guard let startedAt = manualTranscriptionSpeechStartedAt else {
            if bufferedDuration >= Self.manualTranscriptionIdleFlushDuration {
                try await clearIdleManualTranscriptionInput()
            }
            return
        }

        let speechDuration = now.timeIntervalSince(startedAt)
        let silenceDuration = now.timeIntervalSince(manualTranscriptionLastSpeechAt ?? startedAt)
        let activeSpeechDuration = TimeInterval(manualTranscriptionSpeechByteCount) / TimeInterval(bytesPerSecond)
        let translationIdleDuration = manualTranscriptionLastTranslationActivityAt.map {
            now.timeIntervalSince($0)
        }
        let translationIsIdle = translationIdleDuration.map {
            $0 >= Self.manualTranscriptionTranslationIdleCommitDelay
        } ?? true
        let translationAllowsCommit = translationIsIdle ||
            silenceDuration >= Self.manualTranscriptionMaximumTranslationHold
        if speechDuration >= Self.manualTranscriptionMaximumSegmentDuration {
            try await commitManualTranscriptionInput(reason: "max_duration")
        } else if activeSpeechDuration >= Self.manualTranscriptionMinimumSpeechDuration,
                  silenceDuration >= Self.manualTranscriptionSilenceCommitDelay,
                  translationAllowsCommit {
            let reason: String
            if translationIdleDuration == nil {
                reason = "silence"
            } else if translationIsIdle {
                reason = "silence_and_translation_idle"
            } else {
                reason = "silence_after_translation_hold"
            }
            try await commitManualTranscriptionInput(reason: reason)
        } else if activeSpeechDuration < Self.manualTranscriptionMinimumSpeechDuration,
                  silenceDuration >= Self.manualTranscriptionSilenceCommitDelay * 2 {
            // Ignore isolated level spikes without committing the continuous remote audio buffer.
            // A later real utterance can still include the preceding silence as useful prefix audio.
            manualTranscriptionSpeechStartedAt = nil
            manualTranscriptionLastSpeechAt = nil
            manualTranscriptionLastTranslationActivityAt = nil
            manualTranscriptionSpeechChunkCount = 0
            manualTranscriptionSpeechByteCount = 0
            manualTranscriptionRecentSpeechAt.removeAll()
        }
    }

    private func commitManualTranscriptionInput(reason: String) async throws {
        guard manualTranscriptionSpeechChunkCount > 0 else {
            try await clearIdleManualTranscriptionInput()
            return
        }
        guard ManualTranscriptionCommitGate.canBegin(
            pendingBytes: manualTranscriptionPendingByteCount,
            minimumBytes: Self.manualTranscriptionMinimumCommitBytes,
            isCommitting: manualTranscriptionCommitInFlight
        ) else { return }

        manualTranscriptionCommitInFlight = true
        let committedByteCount = manualTranscriptionPendingByteCount
        let committedSpeechChunkCount = manualTranscriptionSpeechChunkCount
        manualTranscriptionTimeline.enqueue(
            totalBytes: totalLiveAudioBytes, pendingBytes: committedByteCount,
            speechStartMS: manualTranscriptionSpeechStartMS
        )
        resetManualTranscriptionBoundaryState()
        defer { manualTranscriptionCommitInFlight = false }

        for session in liveTranscriptionSessions() {
            try await session.client.commitInput()
        }
        diagnostics.event("live.transcription.committed", fields: [
            "bytes": "\(committedByteCount)",
            "reason": reason,
            "speech_chunks": "\(committedSpeechChunkCount)"
        ])
    }

    private func clearIdleManualTranscriptionInput() async throws {
        guard !manualTranscriptionCommitInFlight,
              manualTranscriptionPendingByteCount >= Self.manualTranscriptionMinimumCommitBytes
        else { return }

        manualTranscriptionCommitInFlight = true
        let clearedByteCount = manualTranscriptionPendingByteCount
        resetManualTranscriptionBoundaryState()
        defer { manualTranscriptionCommitInFlight = false }

        for session in liveTranscriptionSessions() {
            try await session.client.clearInput()
        }
        diagnostics.event("live.transcription.idle_cleared", fields: [
            "bytes": "\(clearedByteCount)"
        ])
    }

    private func resetManualTranscriptionBoundaryState() {
        manualTranscriptionPendingByteCount = 0
        manualTranscriptionSpeechStartMS = nil
        manualTranscriptionSpeechStartedAt = nil
        manualTranscriptionLastSpeechAt = nil
        manualTranscriptionLastTranslationActivityAt = nil
        manualTranscriptionSpeechChunkCount = 0
        manualTranscriptionSpeechByteCount = 0
        manualTranscriptionRecentSpeechAt.removeAll()
    }

    private func liveTranscriptionSessions() -> [LiveSession] {
        liveSessions.values.filter { $0.descriptor.kind == .transcription }
    }

    private func resetLiveSessionState() {
        for task in translationReconnectTasks.values { task.cancel() }
        translationReconnectTasks.removeAll()
        liveSourceEntryIDsByItemID.removeAll()
        liveProvisionalSidesByItemID.removeAll()
        manualTranscriptionTimeline.reset()
        liveAudioStartMSByItemID.removeAll()
        liveAudioEndMSByItemID.removeAll()
        liveLogprobsByItemID.removeAll()
        liveFirstTranscriptLogged.removeAll()
        liveTranslationFrameBuffers.removeAll()
        timedTranslationDeltas.removeAll()
        timedTranslationInputDeltas.removeAll()
        transcriptionObservations.removeAll()
        canonicalTurns.removeAll()
        canonicalEntryIDs.removeAll()
        canonicalSourceEntryIDs.removeAll()
        canonicalTranslationEntryIDs.removeAll()
        pendingTranslationEntryIDsByObservationID.removeAll()
        reconciliationTask?.cancel()
        reconciliationTask = nil
        reconciliationEvidenceRevision = 0
        lastAppliedReconciliationRevision = 0
        reconciliationTriggerRevision = 0
        lastStartedReconciliationTriggerRevision = 0
        reconciliationFollowupPending = false
        reconciliationEvidenceArrivedDuringRequest = false
        recoveryAudioBuffer.removeAll(keepingCapacity: false)
        recoveryRequestedObservationIDs.removeAll()
        recoveryPendingObservationIDs.removeAll()
        totalLiveAudioBytes = 0
        resetManualTranscriptionBoundaryState()
    }

    private func startLiveHealthMonitorIfNeeded() {
        guard liveHealthMonitorTask == nil else { return }
        liveHealthMonitorTask = Task { @MainActor [weak self] in
            await self?.runLiveHealthMonitor()
        }
    }

    private func stopLiveHealthMonitor() {
        liveHealthMonitorTask?.cancel()
        liveHealthMonitorTask = nil
    }

    private func runLiveHealthMonitor() async {
        while !Task.isCancelled {
            try? await Task.sleep(nanoseconds: Self.liveHealthMonitorIntervalNanoseconds)
            guard !Task.isCancelled else { break }
            guard connectionState.isActive, !isLiveInputFinished else { continue }

            checkLiveAudioInputHealth()
        }
    }

    private func checkLiveAudioInputHealth() {
        guard launchConfiguration.audioFilePath == nil,
              connectionState.isActive,
              !isLiveInputFinished,
              !isAudioInputPausedForSpokenPlayback
        else {
            return
        }

        let now = dateProvider()
        guard now.timeIntervalSince(lastLiveAudioInputRestartAt) >= Self.liveAudioInputRestartCooldown else {
            return
        }

        let idleDuration = now.timeIntervalSince(lastLiveAudioChunkReceivedAt)
        if audioInput.isRunning, idleDuration < Self.liveAudioInputStallTimeout {
            return
        }

        let reason = audioInput.isRunning ? "stalled" : "not_running"
        diagnostics.event("audio.input.stalled", fields: [
            "idle_ms": "\(Int(max(0, idleDuration) * 1000))",
            "input_running": "\(audioInput.isRunning)",
            "reason": reason
        ])
        restartLiveAudioInput(reason: reason, idleDuration: max(0, idleDuration), at: now)
    }

    private func restartLiveAudioInput(reason: String, idleDuration: TimeInterval, at now: Date) {
        lastLiveAudioInputRestartAt = now
        diagnostics.event("audio.input.restart_attempt", fields: [
            "idle_ms": "\(Int(idleDuration * 1000))",
            "reason": reason
        ])

        do {
            audioInput.stop()
            try startAudioInput()
            diagnostics.event("audio.input.restart_succeeded", fields: [
                "reason": reason
            ])
        } catch {
            diagnostics.event("audio.input.restart_failed", fields: [
                "error": error.localizedDescription,
                "reason": reason
            ])
            failConnection(error.localizedDescription, serious: true)
            stopListening(resetState: false)
        }
    }

    private func logLiveAudioChunk(_ audioData: Data) {
        liveAudioChunkCount += 1
        liveAudioByteCount += audioData.count

        let now = Date()
        let shouldLog = liveAudioChunkCount <= 3 ||
            liveAudioChunkCount % 50 == 0 ||
            now.timeIntervalSince(lastLiveAudioChunkLogAt) >= 5
        guard shouldLog else { return }

        lastLiveAudioChunkLogAt = now
        diagnostics.event("live.audio.chunk", fields: [
            "bytes": "\(audioData.count)",
            "chunk_count": "\(liveAudioChunkCount)",
            "connection_state": connectionState.title,
            "input_level": String(format: "%.4f", inputAudioLevel),
            "input_running": "\(audioInput.isRunning)",
            "live_session_count": "\(liveSessions.count)",
            "phrase_recording": "\(isPhraseRecording)",
            "suppressed": "\(isLiveAudioSuppressed)",
            "total_bytes": "\(liveAudioByteCount)"
        ])
    }

    private func sendPhraseAudio(_ audioData: Data) async throws {
        guard let transcriptionClient = phraseTranscriptionClient else {
            throw PhraseAudioRoutingError.missingRealtimeClient
        }

        try await transcriptionClient.sendAudio(audioData)
        if let translator = phraseRealtimeTranslationClient {
            phraseRealtimeTranslationFrameBuffer.append(audioData)
            while phraseRealtimeTranslationFrameBuffer.count >= Self.realtimeTranslationFrameBytes {
                let frame = Data(phraseRealtimeTranslationFrameBuffer.prefix(Self.realtimeTranslationFrameBytes))
                phraseRealtimeTranslationFrameBuffer.removeFirst(Self.realtimeTranslationFrameBytes)
                try await translator.sendAudio(frame)
            }
        }
    }

    private func bufferPendingPhraseAudio(_ audioData: Data) {
        pendingPhraseAudioChunks.append(audioData)
        pendingPhraseAudioByteCount += audioData.count

        var droppedBytes = 0
        while pendingPhraseAudioByteCount > Self.maxPendingPhraseAudioBytes,
              let droppedChunk = pendingPhraseAudioChunks.first {
            pendingPhraseAudioChunks.removeFirst()
            pendingPhraseAudioByteCount -= droppedChunk.count
            droppedBytes += droppedChunk.count
        }

        if droppedBytes > 0 {
            diagnostics.event("phrase.audio.pending_dropped", fields: [
                "bytes": "\(droppedBytes)",
                "remaining_bytes": "\(pendingPhraseAudioByteCount)"
            ])
        } else if pendingPhraseAudioChunks.count == 1 || pendingPhraseAudioChunks.count % 10 == 0 {
            diagnostics.event("phrase.audio.pending_buffered", fields: [
                "bytes": "\(pendingPhraseAudioByteCount)",
                "chunks": "\(pendingPhraseAudioChunks.count)"
            ])
        }
    }

    private func flushPendingPhraseAudio(sessionID: UUID) async throws {
        guard phraseSessionID == sessionID, phraseClientsReady else { return }
        isFlushingPendingPhraseAudio = true
        var flushedChunks = 0
        var flushedBytes = 0
        defer {
            isFlushingPendingPhraseAudio = false
            if flushedChunks > 0 {
                diagnostics.event("phrase.audio.pending_flushed", fields: [
                    "bytes": "\(flushedBytes)",
                    "chunks": "\(flushedChunks)"
                ])
            }
        }

        while phraseSessionID == sessionID, !pendingPhraseAudioChunks.isEmpty {
            let audioData = pendingPhraseAudioChunks.removeFirst()
            pendingPhraseAudioByteCount -= audioData.count
            try await sendPhraseAudio(audioData)
            flushedChunks += 1
            flushedBytes += audioData.count
        }
    }

    private func waitForPhraseClientsReady(sessionID: UUID) async -> Bool {
        let startedAt = Date()
        let timeout = TimeInterval(Double(Self.phraseClientReadyTimeoutNanoseconds) / 1_000_000_000)
        while phraseSessionID == sessionID, !Task.isCancelled {
            if phraseClientsReady {
                return true
            }

            if Date().timeIntervalSince(startedAt) >= timeout {
                return false
            }

            try? await Task.sleep(nanoseconds: Self.phraseFinishPollNanoseconds)
        }

        return false
    }

    private func waitForPhraseFinalization(sessionID: UUID) async {
        let startedAt = Date()
        let minimumWait = TimeInterval(Double(Self.phraseMinimumFinalizationNanoseconds) / 1_000_000_000)
        let idleWait = TimeInterval(Double(Self.phraseFinalizationIdleNanoseconds) / 1_000_000_000)
        let timeout = TimeInterval(Double(Self.phraseFinalizationTimeoutNanoseconds) / 1_000_000_000)

        while phraseSessionID == sessionID, !Task.isCancelled {
            let now = Date()
            let elapsed = now.timeIntervalSince(startedAt)
            let translationTextIdle = now.timeIntervalSince(phraseLastTranslationTextActivity)

            if phraseTranslationCompleted && (phraseTranscriptionCompleted || elapsed >= minimumWait) {
                diagnostics.event("phrase.finish.ready", fields: [
                    "elapsed_ms": "\(Int(elapsed * 1000))",
                    "reason": "completed"
                ])
                return
            }

            if phraseRealtimeTranslationClient == nil,
               elapsed >= minimumWait,
               phraseReceivedTranslationText,
               translationTextIdle >= idleWait {
                diagnostics.event("phrase.finish.ready", fields: [
                    "elapsed_ms": "\(Int(elapsed * 1000))",
                    "idle_ms": "\(Int(translationTextIdle * 1000))",
                    "reason": "text_idle"
                ])
                return
            }

            if elapsed >= timeout {
                diagnostics.event("phrase.finish.timeout", fields: [
                    "elapsed_ms": "\(Int(elapsed * 1000))",
                    "has_translation_text": "\(phraseReceivedTranslationText)",
                    "transcription_completed": "\(phraseTranscriptionCompleted)",
                    "translation_completed": "\(phraseTranslationCompleted)"
                ])
                return
            }

            try? await Task.sleep(nanoseconds: Self.phraseFinishPollNanoseconds)
        }
    }

    private func consumeLiveTranscription(
        from stream: AsyncThrowingStream<RealtimeEvent, Error>,
        descriptor: LiveSessionDescriptor,
        sessionID: UUID
    ) async {
        do {
            for try await event in stream {
                handleLiveEvent(event, descriptor: descriptor, sessionID: sessionID)
            }
            if !Task.isCancelled {
                handleLiveStreamEnded(
                    reason: "transcription_stream_finished",
                    descriptor: descriptor,
                    error: nil,
                    sessionID: sessionID
                )
            }
        } catch is CancellationError {
        } catch {
            if !Task.isCancelled {
                handleLiveStreamEnded(
                    reason: "transcription_stream_error",
                    descriptor: descriptor,
                    error: error,
                    sessionID: sessionID
                )
            }
        }
    }

    private func consumePhraseTranscription(from stream: AsyncThrowingStream<RealtimeEvent, Error>, sessionID: UUID) async {
        do {
            for try await event in stream {
                guard phraseSessionID == sessionID else { return }
                handlePhraseEvent(event, sessionID: sessionID)
            }
        } catch is CancellationError {
        } catch {
            if !Task.isCancelled, phraseSessionID == sessionID {
                handlePhraseConnectionFailure(error)
            }
        }
    }

    private func isCurrentLiveSession(descriptor: LiveSessionDescriptor, sessionID: UUID?) -> Bool {
        guard let sessionID else { return true }
        return liveSessions[descriptor]?.sessionID == sessionID || drainingLiveSessionIDs.contains(sessionID)
    }

    func handleLiveEvent(_ event: RealtimeEvent, descriptor: LiveSessionDescriptor) {
        handleLiveEvent(event, descriptor: descriptor, sessionID: nil)
    }

    func handleLiveEvent(_ event: RealtimeEvent, descriptor: LiveSessionDescriptor, sessionID: UUID?) {
        guard isCurrentLiveSession(descriptor: descriptor, sessionID: sessionID) else { return }

        if event.errorMessage != nil {
            handleLiveRealtimeError(event, descriptor: descriptor)
            return
        }

        if launchConfiguration.smokeLogTextEnabled, liveSpeechOutput.plays(descriptor),
           event.isTranslationTranscriptDelta, let delta = event.delta {
            diagnostics.event("live.speech.caption", fields: ["text": delta])
        }
        if event.isAudioDelta {
            guard event.type == "session.output_audio.delta", connectionState.isActive,
                  sessionID == liveSessions[descriptor]?.sessionID,
                  liveSpeechOutput.plays(descriptor), !interpreterMuted, !isAudioInputPausedForSpokenPlayback,
                  !isLiveAudioSuppressed, let delta = event.delta,
                  let pcm = Data(base64Encoded: delta) else { return }
            do {
                try liveOutputPlayer.enqueueLive(pcm, diagnostics: diagnostics) { [weak self] in
                    self?.diagnostics.event("live.speech.played", fields: ["kind": descriptor.kind.rawValue,
                        "output": descriptor.kind == .interpreter ? "bilingual" : descriptor.targetLanguageID])
                }
            } catch {
                diagnostics.event("live.speech.playback_failed", fields: ["error": error.localizedDescription])
                failConnection(error.localizedDescription, serious: true)
                stopListening(resetState: false)
            }
            return
        }

        if event.isSessionClosed {
            diagnostics.event("live.session.closed", fields: [
                "kind": descriptor.kind.rawValue,
                "side": descriptor.side.rawValue
            ])
            handleLiveStreamEnded(
                reason: "server_session_closed",
                descriptor: descriptor,
                error: nil,
                sessionID: sessionID
            )
            return
        }

        switch descriptor.kind {
        case .interpreter: break
        case .transcription:
            handleLiveTranscriptionEvent(event, descriptor: descriptor)
        case .translation:
            handleLiveTranslationEvent(event, descriptor: descriptor)
        }
    }

    private func handleLiveTranscriptionEvent(_ event: RealtimeEvent, descriptor: LiveSessionDescriptor) {
        if event.type == "input_audio_buffer.committed", let itemID = event.itemID,
           let range = manualTranscriptionTimeline.acknowledge() {
            liveAudioStartMSByItemID[itemID] = range.lowerBound
            liveAudioEndMSByItemID[itemID] = range.upperBound
            diagnostics.event("live.transcription.committed_range", fields: [
                "item_id": itemID, "audio_start_ms": "\(range.lowerBound)",
                "audio_end_ms": "\(range.upperBound)"
            ])
            return
        }
        if event.type.hasSuffix("speech_started"),
           let itemID = event.itemID,
           let audioStartMS = event.audioStartMS {
            liveAudioStartMSByItemID[itemID] = audioStartMS
            diagnostics.event("live.source.started", fields: [
                "item_id": itemID,
                "audio_start_ms": "\(audioStartMS)"
            ])
            return
        }
        if event.type.hasSuffix("speech_stopped"),
           let itemID = event.itemID,
           let audioEndMS = event.audioEndMS {
            liveAudioEndMSByItemID[itemID] = audioEndMS
            diagnostics.event("live.source.ended", fields: [
                "item_id": itemID,
                "audio_end_ms": "\(audioEndMS)"
            ])
            return
        }
        guard event.isTranscriptionText else { return }
        let itemID = event.itemID ?? "session"
        if let logprobs = event.logprobs {
            liveLogprobsByItemID[itemID, default: []].append(contentsOf: logprobs.compactMap(\.logprob))
        }
        let currentText = liveSourceEntryIDsByItemID[itemID]
            .flatMap { entryID in entries.first(where: { $0.id == entryID })?.text } ?? ""
        let mergedText = RealtimeEvent.mergedText(
            current: currentText,
            incoming: event.bestText,
            isFinal: event.isTranscriptionCompleted
        )
        let text = mergedText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let isFinal = event.isTranscriptionCompleted
        logFirstLiveTranscriptionTranscript(descriptor: descriptor, event: event)
        let side = provisionalSide(for: text, itemID: itemID)
        let language = provisionalLanguage(for: text, side: side)
        let entryID = upsertCanonicalSourceEntry(
            itemID: itemID,
            side: side,
            language: language,
            text: text,
            isFinal: false
        )

        guard isFinal else { return }
        diagnostics.event("live.transcription.finalized", fields: [
            "entry_id": entryID.uuidString,
            "item_id": itemID,
            "side": side.rawValue,
            "source_language": language.id,
            "text_length": "\(text.count)"
        ])
        showTranslationPlaceholder(
            observationID: itemID,
            sourceEntryID: entryID,
            side: side,
            sourceLanguage: language
        )
        let logprobs = liveLogprobsByItemID[itemID] ?? []
        let averageLogprob = logprobs.isEmpty ? event.averageLogprob : logprobs.reduce(0, +) / Double(logprobs.count)
        transcriptionObservations.removeAll { $0.id == itemID }
        let observation = TranscriptionObservation(
                id: itemID,
                createdAt: entries.first(where: { $0.id == entryID })?.createdAt ?? dateProvider(),
                startAudioMS: liveAudioStartMSByItemID[itemID] ?? event.audioStartMS,
                endAudioMS: liveAudioEndMSByItemID[itemID] ?? event.audioEndMS,
                transcript: text,
                recoveredTranscript: nil,
                averageLogprob: averageLogprob,
                translationCandidates: [],
                inputTranscriptCandidates: []
            )
        transcriptionObservations.append(observation)
        transcriptionObservations = Array(transcriptionObservations.suffix(12))
        reconciliationEvidenceRevision += 1
        reconciliationTriggerRevision += 1
        requestRecoveryIfNeeded(for: observation, reason: recoveryReason(for: observation))
        scheduleReconciliation()
    }

    private func handleLiveTranslationEvent(_ event: RealtimeEvent, descriptor: LiveSessionDescriptor) {
        if event.isTranslationInputTranscriptDelta {
            let delta = event.bestText
            guard !delta.isEmpty else { return }
            timedTranslationInputDeltas.append(
                TimedTranslationDelta(
                    descriptor: descriptor,
                    text: delta,
                    elapsedMS: event.elapsedMS,
                    receivedAt: dateProvider()
                )
            )
            timedTranslationInputDeltas = Array(timedTranslationInputDeltas.suffix(500))
            if liveTranscriptionUsesManualTurnDetection {
                manualTranscriptionLastTranslationActivityAt = dateProvider()
            }
            reconciliationEvidenceRevision += 1
            if reconciliationTask != nil {
                reconciliationEvidenceArrivedDuringRequest = true
            }
            diagnostics.event("live.translation.input_transcript_evidence", fields: [
                "elapsed_ms": "\(event.elapsedMS ?? -1)",
                "side": descriptor.side.rawValue,
                "target_language": descriptor.targetLanguageID,
                "text_length": "\(delta.count)"
            ])
            return
        }
        guard event.isTranslationTranscriptDelta else { return }
        let delta = event.bestText
        guard !delta.isEmpty else { return }

        timedTranslationDeltas.append(
            TimedTranslationDelta(
                descriptor: descriptor,
                text: delta,
                elapsedMS: event.elapsedMS,
                receivedAt: dateProvider()
            )
        )
        timedTranslationDeltas = Array(timedTranslationDeltas.suffix(500))
        if liveTranscriptionUsesManualTurnDetection {
            manualTranscriptionLastTranslationActivityAt = dateProvider()
        }
        reconciliationEvidenceRevision += 1
        if reconciliationTask != nil {
            reconciliationEvidenceArrivedDuringRequest = true
        }
        diagnostics.event("live.translation.evidence", fields: [
            "elapsed_ms": "\(event.elapsedMS ?? -1)",
            "side": descriptor.side.rawValue,
            "target_language": descriptor.targetLanguageID,
            "text_length": "\(delta.count)"
        ])
    }

    private func scheduleReconciliation() {
        guard !transcriptionObservations.isEmpty,
              reconciliationTriggerRevision > lastStartedReconciliationTriggerRevision ||
                reconciliationFollowupPending,
              reconciliationTask == nil,
              let apiKey = currentAPIKey()
        else { return }

        reconciliationTask = Task { @MainActor [weak self] in
            guard let self else { return }

            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else {
                self.reconciliationTask = nil
                return
            }

            for _ in 0..<6 where !self.recoveryPendingObservationIDs.isEmpty {
                try? await Task.sleep(nanoseconds: 250_000_000)
                guard !Task.isCancelled else {
                    self.reconciliationTask = nil
                    return
                }
            }

            let hasNewTrigger = self.reconciliationTriggerRevision >
                self.lastStartedReconciliationTriggerRevision
            guard hasNewTrigger || self.reconciliationFollowupPending else {
                self.reconciliationTask = nil
                return
            }
            let allowsEvidenceFollowup = hasNewTrigger
            if hasNewTrigger {
                self.lastStartedReconciliationTriggerRevision = self.reconciliationTriggerRevision
            }
            self.reconciliationFollowupPending = false
            self.reconciliationEvidenceArrivedDuringRequest = false
            let requestTriggerRevision = self.reconciliationTriggerRevision
            defer {
                self.reconciliationTask = nil
                if self.reconciliationTriggerRevision > requestTriggerRevision {
                    self.scheduleReconciliation()
                } else if allowsEvidenceFollowup,
                          self.reconciliationEvidenceArrivedDuringRequest {
                    self.reconciliationFollowupPending = true
                    self.scheduleReconciliation()
                }
            }

            let revision = self.reconciliationEvidenceRevision
            let snapshotDate = self.dateProvider()
            let requestedObservationIDs = LiveCaptionEvidence.mutableObservationIDs(
                observations: self.transcriptionObservations, turns: self.canonicalTurns
            )
            let mutableObservations = self.transcriptionObservations.filter {
                requestedObservationIDs.contains($0.id)
            }.map { observation in
                var enriched = observation
                enriched.translationCandidates = self.translationCandidates(
                    for: observation,
                    through: snapshotDate
                )
                enriched.inputTranscriptCandidates = self.inputTranscriptCandidates(
                    for: observation,
                    through: snapshotDate
                )
                return enriched
            }
            let mutableObservationIDs = Set(mutableObservations.map(\.id))
            let mutableTurns = self.canonicalTurns.filter {
                !mutableObservationIDs.isDisjoint(with: $0.observationIDs)
            }
            let frozenTurns = Array(self.canonicalTurns.filter {
                mutableObservationIDs.isDisjoint(with: $0.observationIDs)
            }.suffix(8))

            self.diagnostics.event("live.reconciliation.requested", fields: [
                "frozen_turns": "\(frozenTurns.count)",
                "mutable_observations": "\(mutableObservations.count)",
                "mutable_turns": "\(mutableTurns.count)",
                "revision": "\(revision)"
            ])

            do {
                let result = try await self.httpService.reconcile(
                    frozenTurns: frozenTurns,
                    mutableTurns: mutableTurns,
                    observations: mutableObservations,
                    sourceLanguage: self.settings.sourceLanguage,
                    targetLanguage: self.settings.targetLanguage,
                    isTwoPerson: self.settings.conversationMode == .twoPerson,
                    conversationContext: self.settings.conversationContext,
                    glossary: self.settings.transcriptionKeywords,
                    apiKey: apiKey
                )
                try Task.checkCancellation()
                self.applyReconciliation(
                    result,
                    observations: mutableObservations,
                    revision: revision,
                    evidenceThrough: snapshotDate
                )
            } catch is CancellationError {
            } catch {
                self.lastAppliedReconciliationRevision = revision
                self.diagnostics.event("live.reconciliation.failed", fields: [
                    "error": error.localizedDescription,
                    "revision": "\(revision)",
                    "serious": "\(ListenerErrorClassifier.isSerious(error: error))"
                ])
            }
        }
    }

    private func translationCandidates(
        for observation: TranscriptionObservation,
        through snapshotDate: Date
    ) -> [RealtimeTranslationCandidate] {
        let relevant = timedTranslationDeltas.filter { delta in
            guard delta.receivedAt <= snapshotDate else { return false }
            if let start = observation.startAudioMS,
               let end = observation.endAudioMS,
               let elapsed = delta.elapsedMS {
                return elapsed >= max(0, start - 500) && elapsed <= end + 1_500
            }
            return delta.receivedAt >= observation.createdAt.addingTimeInterval(-1.5) &&
                delta.receivedAt <= observation.createdAt.addingTimeInterval(3.0)
        }

        return Dictionary(grouping: relevant, by: \.descriptor).compactMap { descriptor, deltas in
            let text = deltas.map(\.text).joined().trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            return RealtimeTranslationCandidate(
                targetLanguageID: descriptor.targetLanguageID,
                text: text,
                startAudioMS: deltas.compactMap(\.elapsedMS).min(),
                endAudioMS: deltas.compactMap(\.elapsedMS).max()
            )
        }
    }

    private func inputTranscriptCandidates(
        for observation: TranscriptionObservation,
        through snapshotDate: Date
    ) -> [RealtimeInputTranscriptCandidate] {
        let relevant = timedTranslationInputDeltas.filter { delta in
            guard delta.receivedAt <= snapshotDate else { return false }
            if let start = observation.startAudioMS,
               let end = observation.endAudioMS,
               let elapsed = delta.elapsedMS {
                return elapsed >= max(0, start - 500) && elapsed <= end + 1_500
            }
            return delta.receivedAt >= observation.createdAt.addingTimeInterval(-1.5) &&
                delta.receivedAt <= observation.createdAt.addingTimeInterval(3.0)
        }

        return Dictionary(grouping: relevant, by: \.descriptor).compactMap { descriptor, deltas in
            let text = deltas.map(\.text).joined().trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            return RealtimeInputTranscriptCandidate(
                translatorTargetLanguageID: descriptor.targetLanguageID,
                text: text,
                startAudioMS: deltas.compactMap(\.elapsedMS).min(),
                endAudioMS: deltas.compactMap(\.elapsedMS).max()
            )
        }
    }

    private func recoveryReason(for observation: TranscriptionObservation) -> String? {
        if liveTranscriptionUsesManualTurnDetection {
            return "manual_turn_boundary"
        }
        if let averageLogprob = observation.averageLogprob, averageLogprob < -0.8 {
            return "low_logprob"
        }
        if observation.transcript.trimmingCharacters(in: .whitespacesAndNewlines).count < 3 {
            return "implausibly_short"
        }
        if let start = observation.startAudioMS,
           let end = observation.endAudioMS,
           end - start >= 11_500 {
            return "maximum_duration_boundary"
        }
        if settings.conversationMode == .twoPerson {
            let source = languageIdentityFilter.verdict(
                for: observation.transcript,
                expectedLanguage: settings.sourceLanguage
            )
            let target = languageIdentityFilter.verdict(
                for: observation.transcript,
                expectedLanguage: settings.targetLanguage
            )
            if source.isRejected == target.isRejected {
                return "mixed_or_ambiguous_language"
            }
        }
        return nil
    }

    private func requestRecoveryIfNeeded(
        for observation: TranscriptionObservation,
        reason: String?
    ) {
        guard let reason,
              !recoveryRequestedObservationIDs.contains(observation.id),
              let apiKey = currentAPIKey(),
              let pcm16 = recoveryAudio(for: observation),
              !pcm16.isEmpty
        else { return }
        recoveryRequestedObservationIDs.insert(observation.id)
        recoveryPendingObservationIDs.insert(observation.id)
        let languages = [settings.sourceLanguageID, settings.targetLanguageID]
        let context = settings.conversationContext
        let keywords = settings.transcriptionKeywords
        let recentTurns = canonicalTurns.suffix(4).map(\.sourceText)
        diagnostics.event("live.transcription.recovery.requested", fields: [
            "audio_bytes": "\(pcm16.count)",
            "item_id": observation.id,
            "reason": reason
        ])

        Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                self.recoveryPendingObservationIDs.remove(observation.id)
            }
            do {
                let recovered = try await self.httpService.retranscribe(
                    pcm16: pcm16,
                    languages: languages,
                    conversationContext: context,
                    keywords: keywords,
                    recentSourceTurns: recentTurns,
                    apiKey: apiKey
                )
                guard !recovered.isEmpty,
                      let index = self.transcriptionObservations.firstIndex(where: { $0.id == observation.id })
                else { return }
                self.transcriptionObservations[index].recoveredTranscript = recovered
                self.reconciliationEvidenceRevision += 1
                self.reconciliationTriggerRevision += 1
                var fields = ["item_id": observation.id, "text_length": "\(recovered.count)"]
                if self.launchConfiguration.smokeLogTextEnabled { fields["text"] = recovered }
                self.diagnostics.event("live.transcription.recovery.completed", fields: fields)
                self.scheduleReconciliation()
            } catch {
                self.diagnostics.event("live.transcription.recovery.failed", fields: [
                    "error": error.localizedDescription,
                    "item_id": observation.id
                ])
            }
        }
    }

    private func recoveryAudio(for observation: TranscriptionObservation) -> Data? {
        RollingAudioBuffer.recoveryAudio(
            recoveryAudioBuffer, totalBytes: totalLiveAudioBytes,
            startAudioMS: observation.startAudioMS, endAudioMS: observation.endAudioMS
        )
    }

    private func applyReconciliation(
        _ result: OpenAIReconciliationResult,
        observations: [TranscriptionObservation],
        revision: Int,
        evidenceThrough snapshotDate: Date
    ) {
        guard revision >= lastAppliedReconciliationRevision else {
            diagnostics.event("live.reconciliation.dropped", fields: [
                "reason": "stale_revision",
                "revision": "\(revision)"
            ])
            return
        }

        let mutableIDs = Set(observations.map(\.id))
        let observationsByID = Dictionary(uniqueKeysWithValues: observations.map { ($0.id, $0) })
        let retained = canonicalTurns.filter {
            mutableIDs.isDisjoint(with: $0.observationIDs)
        }.map { turn in
            CanonicalTurn(
                id: turn.id,
                observationIDs: turn.observationIDs,
                segmentIndex: turn.segmentIndex,
                createdAt: turn.createdAt,
                startAudioMS: turn.startAudioMS,
                endAudioMS: turn.endAudioMS,
                speakerSide: turn.speakerSide,
                sourceLanguageID: turn.sourceLanguageID,
                sourceText: turn.sourceText,
                targetLanguageID: turn.targetLanguageID,
                translatedText: turn.translatedText,
                state: .final
            )
        }
        let replacements = result.turns.map { turn -> CanonicalTurn in
            let evidence = turn.observationIDs.compactMap { observationsByID[$0] }
            let createdAt = evidence.map(\.createdAt).min() ?? dateProvider()
            let stableID = "\(turn.observationIDs.joined(separator: "+"))#\(turn.segmentIndex)"
            return CanonicalTurn(
                id: stableID,
                observationIDs: turn.observationIDs,
                segmentIndex: turn.segmentIndex,
                createdAt: createdAt,
                startAudioMS: evidence.compactMap(\.startAudioMS).min(),
                endAudioMS: evidence.compactMap(\.endAudioMS).max(),
                speakerSide: settings.conversationMode == .standard ? .sourceSpeaker : turn.speakerSide,
                sourceLanguageID: turn.sourceLanguageID,
                sourceText: turn.sourceText,
                targetLanguageID: turn.targetLanguageID,
                translatedText: turn.translatedText,
                state: turn.uncertain ? .uncertain : .final
            )
        }
        canonicalTurns = (retained + replacements).sorted {
            if $0.createdAt == $1.createdAt { return $0.segmentIndex < $1.segmentIndex }
            return $0.createdAt < $1.createdAt
        }
        for turn in replacements where turn.state == .uncertain {
            for observationID in turn.observationIDs {
                if let observation = transcriptionObservations.first(where: { $0.id == observationID }) {
                    requestRecoveryIfNeeded(for: observation, reason: "reconciliation_uncertainty")
                }
            }
        }
        lastAppliedReconciliationRevision = revision

        timedTranslationDeltas.removeAll { $0.receivedAt <= snapshotDate }
        timedTranslationInputDeltas.removeAll { $0.receivedAt <= snapshotDate }
        renderCanonicalTurns()
        diagnostics.event("live.reconciliation.completed", fields: [
            "canonical_turns": "\(canonicalTurns.count)",
            "revision": "\(revision)",
            "returned_turns": "\(result.turns.count)"
        ])
    }

    private func renderCanonicalTurns() {
        let observationIDs = Set(canonicalTurns.flatMap(\.observationIDs))
        let provisionalSourceIDs = observationIDs.compactMap { liveSourceEntryIDsByItemID[$0] }
        let pendingTranslationIDsByObservationID = pendingTranslationEntryIDsByObservationID
        let pendingTranslationIDs = observationIDs.compactMap {
            pendingTranslationIDsByObservationID[$0]
        }
        let IDsToRemove = canonicalEntryIDs
            .union(provisionalSourceIDs)
            .union(pendingTranslationIDs)
        entries.removeAll { IDsToRemove.contains($0.id) }
        canonicalEntryIDs.removeAll()
        pendingTranslationEntryIDsByObservationID = pendingTranslationEntryIDsByObservationID.filter {
            !observationIDs.contains($0.key)
        }
        var claimedPendingTranslationIDs: Set<UUID> = []

        for turn in canonicalTurns {
            let sourceID = canonicalSourceEntryIDs[turn.id] ?? UUID()
            canonicalSourceEntryIDs[turn.id] = sourceID
            let sourceEntry = TranscriptEntry(
                id: sourceID,
                createdAt: turn.createdAt,
                language: LanguageOption.option(for: turn.sourceLanguageID),
                text: turn.sourceText,
                laneKind: .source,
                speakerSide: turn.speakerSide,
                isFinal: true,
                isUncertain: turn.state == .uncertain
            )
            entries.append(sourceEntry)
            canonicalEntryIDs.insert(sourceID)
            logLiveEntryEvent("live.entry.finalized", entry: sourceEntry, reason: "canonical_reconciliation")

            if !turn.translatedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let pendingTranslationID = turn.observationIDs
                    .compactMap { pendingTranslationIDsByObservationID[$0] }
                    .first { !claimedPendingTranslationIDs.contains($0) }
                let translationID = canonicalTranslationEntryIDs[turn.id] ?? pendingTranslationID ?? UUID()
                if let pendingTranslationID {
                    claimedPendingTranslationIDs.insert(pendingTranslationID)
                }
                canonicalTranslationEntryIDs[turn.id] = translationID
                let translationEntry = TranscriptEntry(
                    id: translationID,
                    createdAt: turn.createdAt,
                    language: LanguageOption.option(for: turn.targetLanguageID),
                    text: turn.translatedText,
                    laneKind: .translation,
                    speakerSide: turn.speakerSide,
                    isFinal: true,
                    isUncertain: turn.state == .uncertain
                )
                entries.append(translationEntry)
                canonicalEntryIDs.insert(translationID)
                logLiveEntryEvent("live.entry.finalized", entry: translationEntry, reason: "canonical_reconciliation")
            }
            var fields: [String: String] = [
                "id": turn.id,
                "observation_ids": turn.observationIDs.joined(separator: ","),
                "segment_index": "\(turn.segmentIndex)",
                "side": turn.speakerSide.rawValue,
                "source_language": turn.sourceLanguageID,
                "source_text_length": "\(turn.sourceText.count)",
                "target_language": turn.targetLanguageID,
                "translation_text_length": "\(turn.translatedText.count)",
                "state": turn.state.rawValue
            ]
            if let start = turn.startAudioMS { fields["audio_start_ms"] = "\(start)" }
            if let end = turn.endAudioMS { fields["audio_end_ms"] = "\(end)" }
            if launchConfiguration.smokeLogTextEnabled {
                fields["source_text"] = turn.sourceText
                fields["translated_text"] = turn.translatedText
            }
            diagnostics.event("live.canonical.turn", fields: fields)
        }

        entries.sort {
            if $0.createdAt == $1.createdAt { return $0.laneKind == .source && $1.laneKind == .translation }
            return $0.createdAt < $1.createdAt
        }
        trimEntriesIfNeeded()
        bumpTranscriptRevision()
        captureConversationLogSnapshot(debounced: true)
    }

    private func provisionalSide(for text: String, itemID: String) -> ConversationSide {
        guard settings.conversationMode == .twoPerson else { return .sourceSpeaker }

        let sourceVerdict = languageIdentityFilter.verdict(for: text, expectedLanguage: settings.sourceLanguage)
        let targetVerdict = languageIdentityFilter.verdict(for: text, expectedLanguage: settings.targetLanguage)
        let side: ConversationSide
        if sourceVerdict.isRejected, !targetVerdict.isRejected {
            side = .targetSpeaker
        } else if targetVerdict.isRejected, !sourceVerdict.isRejected {
            side = .sourceSpeaker
        } else if sourceVerdict.detectedLanguageID == settings.targetLanguageID {
            side = .targetSpeaker
        } else if targetVerdict.detectedLanguageID == settings.sourceLanguageID {
            side = .sourceSpeaker
        } else {
            side = liveProvisionalSidesByItemID[itemID] ?? .sourceSpeaker
        }
        liveProvisionalSidesByItemID[itemID] = side
        return side
    }

    private func languageForSpeakerSide(_ side: ConversationSide) -> LanguageOption {
        side == .sourceSpeaker ? settings.sourceLanguage : settings.targetLanguage
    }

    private func provisionalLanguage(for text: String, side: ConversationSide) -> LanguageOption {
        guard settings.conversationMode == .standard else {
            return languageForSpeakerSide(side)
        }

        let sourceVerdict = languageIdentityFilter.verdict(
            for: text,
            expectedLanguage: settings.sourceLanguage
        )
        if sourceVerdict.detectedLanguageID == settings.targetLanguageID {
            return settings.targetLanguage
        }
        return settings.sourceLanguage
    }

    private func oppositeConfiguredLanguage(to language: LanguageOption) -> LanguageOption {
        language.id == settings.sourceLanguageID ? settings.targetLanguage : settings.sourceLanguage
    }

    private func showTranslationPlaceholder(
        observationID: String,
        sourceEntryID: UUID,
        side: ConversationSide,
        sourceLanguage: LanguageOption
    ) {
        guard pendingTranslationEntryIDsByObservationID[observationID] == nil else { return }

        let sourceCreatedAt = entries.first(where: { $0.id == sourceEntryID })?.createdAt ?? dateProvider()
        let entry = TranscriptEntry(
            createdAt: sourceCreatedAt,
            language: oppositeConfiguredLanguage(to: sourceLanguage),
            laneKind: .translation,
            speakerSide: side,
            isFinal: false,
            isTranslating: true
        )
        entries.append(entry)
        pendingTranslationEntryIDsByObservationID[observationID] = entry.id
        entries.sort {
            if $0.createdAt == $1.createdAt {
                return $0.laneKind == .source && $1.laneKind == .translation
            }
            return $0.createdAt < $1.createdAt
        }
        trimEntriesIfNeeded()
        logLiveEntryEvent("live.entry.created", entry: entry, reason: "canonical_translation_pending")
        diagnostics.event("live.translation.placeholder.created", fields: [
            "entry_id": entry.id.uuidString,
            "observation_id": observationID,
            "side": side.rawValue,
            "target_language": entry.language.id
        ])
        bumpTranscriptRevision()
    }

    @discardableResult
    private func upsertCanonicalSourceEntry(
        itemID: String,
        side: ConversationSide,
        language: LanguageOption,
        text: String,
        isFinal: Bool
    ) -> UUID {
        if let entryID = liveSourceEntryIDsByItemID[itemID],
           let index = entries.firstIndex(where: { $0.id == entryID }) {
            let changed = entries[index].text != text ||
                entries[index].speakerSide != side ||
                entries[index].language != language ||
                entries[index].isFinal != isFinal
            entries[index].text = text
            entries[index].speakerSide = side
            entries[index].language = language
            entries[index].isFinal = isFinal
            if changed {
                logLiveEntryEvent(
                    isFinal ? "live.entry.finalized" : "live.entry.updated",
                    entry: entries[index],
                    reason: isFinal ? "transcription_completed" : "transcription_delta"
                )
                bumpTranscriptRevision()
            }
            return entryID
        }

        let entry = TranscriptEntry(
            language: language,
            text: text,
            laneKind: .source,
            speakerSide: side,
            isFinal: isFinal
        )
        entries.append(entry)
        liveSourceEntryIDsByItemID[itemID] = entry.id
        trimEntriesIfNeeded()
        logLiveEntryEvent("live.entry.created", entry: entry, reason: "transcription_item")
        bumpTranscriptRevision()
        return entry.id
    }

    private func handlePhraseEvent(_ event: RealtimeEvent, sessionID: UUID) {
        guard phraseSessionID == sessionID else { return }
        if event.errorMessage != nil {
            handlePhraseRealtimeError(event)
            return
        }

        phraseLastRealtimeActivity = Date()
        guard event.isTranscriptionText else { return }
        let text = event.bestText
        guard !text.isEmpty else { return }
        let direction = phraseDirection ?? settings.targetSpeakerPhraseDirection
        let isFinal = event.isTranscriptionCompleted
        phraseReceivedTranscriptionText = true
        phraseTranscriptionCompleted = isFinal
        updatePhrasePreviewEntry(
            laneKind: .source,
            language: direction.source,
            incomingText: text,
            isFinal: isFinal,
            direction: direction
        )
        diagnostics.event(isFinal ? "phrase.transcript.completed" : "phrase.transcript.delta", fields: [
            "side": direction.side.rawValue,
            "source_language": direction.source.id,
            "target_language": direction.target.id,
            "text_length": "\(text.count)",
            "type": event.type
        ])
        bumpTranscriptRevision()

        guard isFinal else { return }
        if phraseRealtimeTranslationClient == nil {
            startPhraseTranslation(transcript: text, direction: direction, sessionID: sessionID)
        }
    }

    private func consumePhraseRealtimeTranslation(
        from stream: AsyncThrowingStream<RealtimeEvent, Error>,
        sessionID: UUID
    ) async {
        do {
            for try await event in stream {
                guard phraseSessionID == sessionID else { return }
                if let message = event.errorMessage {
                    diagnostics.event("phrase.translation.realtime_failed", fields: ["error": message])
                    await fallbackPhraseTranslationAfterRealtimeFailure(sessionID: sessionID)
                    return
                }
                phraseLastRealtimeActivity = Date()
                if event.isTranslationTranscriptDelta {
                    let delta = event.bestText
                    guard !delta.isEmpty else { continue }
                    phraseReceivedTranslationText = true
                    phraseLastTranslationTextActivity = Date()
                    let direction = phraseDirection ?? settings.targetSpeakerPhraseDirection
                    updatePhrasePreviewEntry(
                        laneKind: .translation,
                        language: direction.target,
                        incomingText: delta,
                        isFinal: false,
                        direction: direction
                    )
                    bumpTranscriptRevision()
                } else if event.isAudioDelta,
                          let audio = Data(base64Encoded: event.delta ?? "") {
                    phraseRealtimeTranslatedAudio.append(audio)
                } else if event.isSessionClosed {
                    phraseTranslationCompleted = true
                    let direction = phraseDirection ?? settings.targetSpeakerPhraseDirection
                    if let index = phrasePreviewEntries.firstIndex(where: { $0.laneKind == .translation }) {
                        phrasePreviewEntries[index].isFinal = true
                    }
                    diagnostics.event("phrase.translation.realtime_completed", fields: [
                        "audio_bytes": "\(phraseRealtimeTranslatedAudio.count)",
                        "has_text": "\(phraseReceivedTranslationText)",
                        "side": direction.side.rawValue,
                        "source_language": direction.source.id,
                        "target_language": direction.target.id
                    ])
                    bumpTranscriptRevision()
                    return
                }
            }
            if !Task.isCancelled, phraseSessionID == sessionID, !phraseTranslationCompleted {
                diagnostics.event("phrase.translation.realtime_failed", fields: [
                    "error": "translation_stream_ended_without_session_closed"
                ])
                await fallbackPhraseTranslationAfterRealtimeFailure(sessionID: sessionID)
            }
        } catch is CancellationError {
        } catch {
            guard phraseSessionID == sessionID else { return }
            diagnostics.event("phrase.translation.realtime_failed", fields: [
                "error": error.localizedDescription
            ])
            await fallbackPhraseTranslationAfterRealtimeFailure(sessionID: sessionID)
        }
    }

    private func fallbackPhraseTranslationAfterRealtimeFailure(sessionID: UUID) async {
        guard phraseSessionID == sessionID else { return }
        await phraseRealtimeTranslationClient?.disconnect()
        phraseRealtimeTranslationClient = nil
        phraseRealtimeTranslatedAudio.removeAll(keepingCapacity: false)
        let transcript = phrasePreviewEntries
            .first(where: { $0.laneKind == .source })?
            .text
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !transcript.isEmpty, let direction = phraseDirection {
            startPhraseTranslation(transcript: transcript, direction: direction, sessionID: sessionID)
        }
    }

    private func startPhraseTranslation(
        transcript: String,
        direction: PhraseDirection,
        sessionID: UUID
    ) {
        guard phraseTranslationTask == nil,
              let apiKey = currentAPIKey()
        else { return }

        phraseLastTranslationTextActivity = Date()
        diagnostics.event("phrase.translation.requested", fields: [
            "model": OpenAIModels.translation,
            "side": direction.side.rawValue,
            "source_language": direction.source.id,
            "target_language": direction.target.id,
            "text_length": "\(transcript.count)"
        ])

        phraseTranslationTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.phraseTranslationTask = nil }
            do {
                let result = try await self.httpService.translate(
                    text: transcript,
                    sourceLanguage: direction.source,
                    targetLanguage: direction.target,
                    recentContext: [],
                    isTwoPerson: false,
                    apiKey: apiKey
                )
                try Task.checkCancellation()
                guard self.phraseSessionID == sessionID else { return }
                let translation = result.segments
                    .map(\.translatedText)
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
                    .joined(separator: " ")
                guard !translation.isEmpty else {
                    throw OpenAIHTTPError.invalidResponse
                }

                self.phraseReceivedTranslationText = true
                self.phraseTranslationCompleted = true
                self.phraseLastTranslationTextActivity = Date()
                self.updatePhrasePreviewEntry(
                    laneKind: .translation,
                    language: direction.target,
                    incomingText: translation,
                    isFinal: true,
                    direction: direction
                )
                self.diagnostics.event("phrase.translation.completed", fields: [
                    "route": result.route.rawValue,
                    "side": direction.side.rawValue,
                    "source_language": direction.source.id,
                    "target_language": direction.target.id,
                    "text_length": "\(translation.count)"
                ])
                self.bumpTranscriptRevision()
            } catch is CancellationError {
            } catch {
                guard self.phraseSessionID == sessionID else { return }
                self.phraseTranslationCompleted = true
                self.diagnostics.event("phrase.translation.failed", fields: [
                    "error": error.localizedDescription,
                    "serious": "\(ListenerErrorClassifier.isSerious(error: error))"
                ])
                if ListenerErrorClassifier.isSerious(error: error) {
                    self.failConnection(error.localizedDescription, serious: true)
                }
            }
        }
    }

    private func logFirstLiveTranscriptionTranscript(descriptor: LiveSessionDescriptor, event: RealtimeEvent) {
        guard !liveFirstTranscriptLogged.contains(descriptor) else { return }
        liveFirstTranscriptLogged.insert(descriptor)
        diagnostics.event("live.transcription.transcript.first", fields: [
            "side": descriptor.side.rawValue,
            "source_language": descriptor.sourceLanguageID,
            "target_language": descriptor.targetLanguageID,
            "type": event.type
        ])
    }

    private func updatePhrasePreviewEntry(
        laneKind: TranscriptLaneKind,
        language: LanguageOption,
        incomingText: String,
        isFinal: Bool,
        direction: PhraseDirection
    ) {
        let trimmedIncoming = incomingText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedIncoming.isEmpty else { return }

        if let index = phrasePreviewEntries.firstIndex(where: { $0.laneKind == laneKind }) {
            phrasePreviewEntries[index].text = mergedRealtimeText(
                current: phrasePreviewEntries[index].text,
                incoming: incomingText,
                isFinal: isFinal
            )
            phrasePreviewEntries[index].isFinal = isFinal
            return
        }

        phrasePreviewEntries.append(
            TranscriptEntry(
                language: language,
                text: incomingText,
                laneKind: laneKind,
                speakerSide: direction.side,
                isPhrase: true,
                isFinal: isFinal,
                visibleOnBothSides: settings.conversationMode == .twoPerson
            )
        )
    }

    private func finalizedPhrasePreviewEntries() -> [TranscriptEntry] {
        phrasePreviewEntries.compactMap { entry in
            let trimmedText = entry.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedText.isEmpty else { return nil }
            var finalized = entry
            finalized.isFinal = true
            return finalized
        }
    }

    private func logLiveEntryEvent(_ name: String, entry: TranscriptEntry, reason: String) {
        var fields = [
            "final": "\(entry.isFinal)",
            "id": entry.id.uuidString,
            "lane": entry.laneKind.rawValue,
            "language": entry.language.id,
            "reason": reason,
            "side": entry.speakerSide.rawValue,
            "text_length": "\(entry.text.count)",
            "entry_count": "\(entries.count)"
        ]
        if launchConfiguration.smokeLogTextEnabled {
            fields["text"] = entry.text
        }
        diagnostics.event(name, fields: fields)
    }

    private func trimEntriesIfNeeded() {
        if entries.count > 400 {
            let removedIDs = Set(entries.prefix(entries.count - 400).map(\.id))
            retainedConversationLogEntryIDs.formUnion(removedIDs)
            entries.removeFirst(entries.count - 400)
            liveSourceEntryIDsByItemID = liveSourceEntryIDsByItemID.filter { !removedIDs.contains($0.value) }
        }
    }

    @discardableResult
    private func mergedRealtimeText(current: String, incoming: String, isFinal: Bool) -> String {
        RealtimeEvent.mergedText(current: current, incoming: incoming, isFinal: isFinal)
    }

    private func interruptPhrase(reason: String) {
        diagnostics.event("phrase.interrupted", fields: ["reason": reason])
        phraseFinishTask?.cancel()
        phraseFinishTask = nil
        phraseTranslationTask?.cancel()
        phraseTranslationTask = nil
        player.stop()

        let transcriber = phraseTranscriptionClient
        let translator = phraseRealtimeTranslationClient
        Task {
            await transcriber?.disconnect()
            await translator?.disconnect()
        }

        for task in phraseReceiveTasks {
            task.cancel()
        }
        phraseReceiveTasks.removeAll()
        phraseTranscriptionClient = nil
        phraseRealtimeTranslationClient = nil
        phraseSessionID = nil
        phraseDirection = nil
        isPhraseRecording = false
        pendingPhraseAudioChunks.removeAll()
        pendingPhraseAudioByteCount = 0
        phraseClientsReady = false
        isFlushingPendingPhraseAudio = false
        phraseTranscriptionCompleted = false
        phraseTranslationCompleted = false
        phraseReceivedTranscriptionText = false
        phraseReceivedTranslationText = false
        phraseLastRealtimeActivity = Date.distantPast
        phraseLastTranslationTextActivity = Date.distantPast
        phraseRealtimeTranslationFrameBuffer.removeAll(keepingCapacity: false)
        phraseRealtimeTranslatedAudio.removeAll(keepingCapacity: false)
        resumeLiveAudio(reason: "phrase")

        let completedEntries = finalizedPhrasePreviewEntries()
        if !completedEntries.isEmpty {
            entries.append(contentsOf: completedEntries)
            trimEntriesIfNeeded()
        }
        phrasePreviewEntries.removeAll()
        bumpTranscriptRevision()
    }

    private func endPhrasePlayback(sessionID: UUID) async {
        guard phraseSessionID == sessionID else { return }
        defer {
            resumeLiveAudio(reason: "phrase")
        }

        let realtimeTranslatedAudio = phraseRealtimeTranslatedAudio
        await phraseTranscriptionClient?.disconnect()
        await phraseRealtimeTranslationClient?.disconnect()
        phraseTranslationTask?.cancel()
        phraseTranslationTask = nil
        for task in phraseReceiveTasks {
            task.cancel()
        }
        phraseReceiveTasks.removeAll()
        phraseTranscriptionClient = nil
        phraseRealtimeTranslationClient = nil
        isPhraseRecording = false
        phraseSessionID = nil
        phraseDirection = nil
        phraseFinishTask = nil

        let completedPhraseEntries = finalizedPhrasePreviewEntries()
        if !completedPhraseEntries.isEmpty {
            entries.append(contentsOf: completedPhraseEntries)
            trimEntriesIfNeeded()
            bumpTranscriptRevision()
        }

        phrasePreviewEntries.removeAll()
        bumpTranscriptRevision()
        if shouldStopAudioWhenPhraseEnds && !connectionState.isActive {
            audioInput.stop()
        }
        shouldStopAudioWhenPhraseEnds = false

        pendingPhraseAudioChunks.removeAll()
        pendingPhraseAudioByteCount = 0
        phraseClientsReady = false
        isFlushingPendingPhraseAudio = false
        phraseTranscriptionCompleted = false
        phraseTranslationCompleted = false
        phraseReceivedTranscriptionText = false
        phraseReceivedTranslationText = false
        phraseLastRealtimeActivity = Date.distantPast
        phraseLastTranslationTextActivity = Date.distantPast
        phraseRealtimeTranslationFrameBuffer.removeAll(keepingCapacity: false)
        phraseRealtimeTranslatedAudio.removeAll(keepingCapacity: false)

        if !realtimeTranslatedAudio.isEmpty {
            do {
                try await playSpokenAudio(
                    realtimeTranslatedAudio,
                    eventName: "phrase.audio.realtime_played"
                )
                return
            } catch {
                diagnostics.event("phrase.audio.realtime_failed", fields: [
                    "error": error.localizedDescription
                ])
            }
        }

        let fallbackEntry = completedPhraseEntries.first(where: { $0.laneKind == .translation })
        let fallbackText = fallbackEntry?.text.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !fallbackText.isEmpty, let fallbackLanguage = fallbackEntry?.language {
            await playPhraseFallbackSpeech(fallbackText, language: fallbackLanguage)
            return
        }

        diagnostics.event("phrase.audio.empty", fields: [
            "source_text_length": "\(completedPhraseEntries.first(where: { $0.laneKind == .source })?.text.count ?? 0)",
            "translated_text_length": "\(fallbackText.count)"
        ])
    }

    private func playPhraseFallbackSpeech(_ text: String, language: LanguageOption) async {
        do {
            _ = try await speakText(
                text,
                language: language,
                requestedMode: settings.speechOutputMode,
                apiKey: currentAPIKey(),
                voice: settings.ttsVoice,
                speed: settings.ttsSpeed,
                entryID: nil,
                eventName: "phrase.audio.fallback_played",
                suppressesLiveInputDuringPlayback: false,
                updatesSpeechActivity: false
            )
        } catch {
            diagnostics.event("phrase.audio.fallback_failed", fields: [
                "error": error.localizedDescription,
                "serious": "\(ListenerErrorClassifier.isSerious(error: error))"
            ])
            if ListenerErrorClassifier.isSerious(error: error) {
                failConnection(error.localizedDescription, serious: true)
            }
        }
    }

    private func speakText(
        _ text: String,
        language: LanguageOption,
        requestedMode: SpeechOutputMode,
        apiKey: String?,
        voice: String,
        speed: Double,
        entryID: UUID?,
        eventName: String,
        suppressesLiveInputDuringPlayback: Bool,
        updatesSpeechActivity: Bool = true
    ) async throws -> SpeechOutputMode {
        if requestedMode == .onDevice {
            do {
                if updatesSpeechActivity {
                    speechActivity = SpeechActivity(entryID: entryID, phase: .playing)
                }
                try await playSystemSpokenText(
                    text,
                    language: language,
                    speed: speed,
                    eventName: eventName,
                    suppressesLiveInputDuringPlayback: suppressesLiveInputDuringPlayback
                )
                return .onDevice
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                diagnostics.event("speech.device.failed", fields: [
                    "error": error.localizedDescription,
                    "language": language.id
                ])
                guard let apiKey else { throw error }
                diagnostics.event("speech.device.cloud_fallback", fields: [
                    "language": language.id
                ])
                if updatesSpeechActivity {
                    speechActivity = SpeechActivity(entryID: entryID, phase: .generating)
                }
                try await playStreamedCloudSpeech(
                    text,
                    apiKey: apiKey,
                    voice: voice,
                    speed: speed,
                    entryID: entryID,
                    eventName: eventName,
                    suppressesLiveInputDuringPlayback: suppressesLiveInputDuringPlayback,
                    updatesSpeechActivity: updatesSpeechActivity
                )
                return .openAI
            }
        }

        guard let apiKey else {
            throw OpenAIHTTPError.invalidResponse
        }
        try await playStreamedCloudSpeech(
            text,
            apiKey: apiKey,
            voice: voice,
            speed: speed,
            entryID: entryID,
            eventName: eventName,
            suppressesLiveInputDuringPlayback: suppressesLiveInputDuringPlayback,
            updatesSpeechActivity: updatesSpeechActivity
        )
        return .openAI
    }

    private func playSystemSpokenText(
        _ text: String,
        language: LanguageOption,
        speed: Double,
        eventName: String,
        suppressesLiveInputDuringPlayback: Bool
    ) async throws {
        let pausedAudioInput = pauseAudioInputForSpokenPlaybackIfNeeded(reason: eventName)
        if suppressesLiveInputDuringPlayback {
            suppressLiveAudio(reason: eventName)
        }
        defer {
            if pausedAudioInput {
                resumeAudioInputAfterSpokenPlayback(reason: eventName)
            }
            if suppressesLiveInputDuringPlayback {
                resumeLiveAudio(reason: eventName)
            }
        }

        let selection = try await systemSpeechSynthesizer.speak(
            text: text,
            language: language,
            speed: speed
        )
        var fields = [
            "bytes": "0",
            "language": selection.language,
            "provider": SpeechOutputMode.onDevice.rawValue,
            "streamed": "false",
            "voice": selection.name,
            "voice_identifier": selection.identifier,
            "voice_quality": "\(selection.quality)"
        ]
        fields.merge(PCMPlayer.audioSessionDiagnosticFields()) { current, _ in current }
        diagnostics.event(eventName, fields: fields)
    }

    private func playStreamedCloudSpeech(
        _ text: String,
        apiKey: String,
        voice: String,
        speed: Double,
        entryID: UUID?,
        eventName: String,
        suppressesLiveInputDuringPlayback: Bool,
        updatesSpeechActivity: Bool
    ) async throws {
        let stream = try await httpService.streamedSpeech(
            text: text,
            apiKey: apiKey,
            voice: voice,
            speed: speed
        )
        try Task.checkCancellation()
        if updatesSpeechActivity {
            speechActivity = SpeechActivity(entryID: entryID, phase: .playing)
        }
        try await playStreamedSpokenAudio(
            stream,
            eventName: eventName,
            suppressesLiveInputDuringPlayback: suppressesLiveInputDuringPlayback
        )
    }

    private func playSpokenAudio(
        _ audio: Data,
        eventName: String,
        suppressesLiveInputDuringPlayback: Bool = false
    ) async throws {
        let pausedAudioInput = pauseAudioInputForSpokenPlaybackIfNeeded(reason: eventName)
        if suppressesLiveInputDuringPlayback {
            suppressLiveAudio(reason: eventName)
        }
        defer {
            if pausedAudioInput {
                resumeAudioInputAfterSpokenPlayback(reason: eventName)
            }
            if suppressesLiveInputDuringPlayback {
                resumeLiveAudio(reason: eventName)
            }
        }

        let analysis = PCMPlayer.playbackAnalysis(
            forPCM16: audio,
            requestedGain: Float(settings.spokenOutputGain)
        )
        writeSpokenAudioDump(audio, eventName: eventName, analysis: analysis)
        try await player.playPCM16(
            audio,
            gain: Float(settings.spokenOutputGain),
            keepsInputActive: audioInput.isRunning
        )
        var fields = analysis.diagnosticFields
        fields["bytes"] = "\(audio.count)"
        fields.merge(PCMPlayer.audioSessionDiagnosticFields()) { current, _ in current }
        diagnostics.event(eventName, fields: fields)
    }

    private func playStreamedSpokenAudio(
        _ stream: AsyncThrowingStream<Data, Error>,
        eventName: String,
        suppressesLiveInputDuringPlayback: Bool
    ) async throws {
        let pausedAudioInput = pauseAudioInputForSpokenPlaybackIfNeeded(reason: eventName)
        if suppressesLiveInputDuringPlayback {
            suppressLiveAudio(reason: eventName)
        }
        defer {
            if pausedAudioInput {
                resumeAudioInputAfterSpokenPlayback(reason: eventName)
            }
            if suppressesLiveInputDuringPlayback {
                resumeLiveAudio(reason: eventName)
            }
        }

        let result = try await player.playPCM16Stream(
            stream,
            gain: Float(settings.spokenOutputGain),
            keepsInputActive: audioInput.isRunning,
            onPlaybackStarted: { [diagnostics] in
                diagnostics.event("speech.audio.stream_started", fields: [
                    "event_name": eventName,
                    "provider": SpeechOutputMode.openAI.rawValue
                ])
            }
        )
        writeSpokenAudioDump(result.pcmData, eventName: eventName, analysis: result.analysis)
        var fields = result.analysis.diagnosticFields
        fields["bytes"] = "\(result.pcmData.count)"
        fields["provider"] = SpeechOutputMode.openAI.rawValue
        fields["streamed"] = "true"
        fields.merge(PCMPlayer.audioSessionDiagnosticFields()) { current, _ in current }
        diagnostics.event(eventName, fields: fields)
    }

    private func pauseAudioInputForSpokenPlaybackIfNeeded(reason: String) -> Bool {
        guard launchConfiguration.audioFilePath == nil,
              connectionState.isActive,
              audioInput.isRunning,
              !isAudioInputPausedForSpokenPlayback
        else { return false }

        isAudioInputPausedForSpokenPlayback = true
        audioInput.stop()
        diagnostics.event("audio.input.playback_paused", fields: ["reason": reason])
        return true
    }

    private func resumeAudioInputAfterSpokenPlayback(reason: String) {
        guard isAudioInputPausedForSpokenPlayback else { return }
        isAudioInputPausedForSpokenPlayback = false
        guard connectionState.isActive, !isLiveInputFinished else { return }

        do {
            try startAudioInput()
            diagnostics.event("audio.input.playback_resumed", fields: ["reason": reason])
        } catch {
            diagnostics.event("audio.input.playback_resume_failed", fields: [
                "error": error.localizedDescription,
                "reason": reason
            ])
            failConnection(error.localizedDescription, serious: true)
            stopListening(resetState: false)
        }
    }

    private var isLiveAudioSuppressed: Bool {
        !liveAudioSuppressionReasons.isEmpty
    }

    private func suppressLiveAudio(reason: String) {
        let wasSuppressed = isLiveAudioSuppressed
        liveAudioSuppressionReasons[reason, default: 0] += 1
        guard !wasSuppressed else { return }

        liveOutputPlayer.stopLive()
        finishLivePhrases(reason: "live_audio_suppressed")
        diagnostics.event("live.audio.suppressed", fields: [
            "reason": reason
        ])
    }

    private func resumeLiveAudio(reason: String) {
        guard let count = liveAudioSuppressionReasons[reason] else { return }
        if count > 1 {
            liveAudioSuppressionReasons[reason] = count - 1
        } else {
            liveAudioSuppressionReasons.removeValue(forKey: reason)
        }

        guard !isLiveAudioSuppressed else {
            diagnostics.event("live.audio.suppression_continues", fields: [
                "cleared_reason": reason,
                "remaining_reasons": liveAudioSuppressionDescription()
            ])
            return
        }

        diagnostics.event("live.audio.resumed", fields: [
            "reason": reason
        ])
    }

    private func clearLiveAudioSuppression() {
        guard isLiveAudioSuppressed else { return }
        let reasons = liveAudioSuppressionDescription()
        liveAudioSuppressionReasons.removeAll()
        diagnostics.event("live.audio.resumed", fields: [
            "reason": "clear",
            "cleared_reasons": reasons
        ])
    }

    private func liveAudioSuppressionDescription() -> String {
        liveAudioSuppressionReasons
            .map { "\($0.key):\($0.value)" }
            .sorted()
            .joined(separator: ",")
    }

    private func scheduleHoldTestAudioIfNeeded() {
        guard launchConfiguration.holdTestAudioEnabled,
              holdTestAudioTask == nil
        else {
            return
        }

        holdTestAudioTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard !Task.isCancelled else { return }
            await self?.playHoldTestAudioSequence()
        }
    }

    private func playHoldTestAudioSequence() async {
        let steps = holdTestAudioSteps()
        diagnostics.event("hold_test.audio.started", fields: [
            "direction_count": "\(steps.count)",
            "directions": steps.map(\.directionName).joined(separator: ",")
        ])
        defer {
            holdTestAudioTask = nil
        }

        guard !steps.isEmpty else {
            diagnostics.event("hold_test.audio.skipped", fields: ["reason": "no_directions"])
            return
        }
        guard currentAPIKey() != nil else {
            diagnostics.event("hold_test.audio.failed", fields: ["reason": "missing_api_key"])
            return
        }

        for (index, step) in steps.enumerated() {
            guard !Task.isCancelled else {
                diagnostics.event("hold_test.audio.cancelled")
                return
            }

            diagnostics.event("hold_test.audio.direction_started", fields: [
                "direction": step.directionName,
                "index": "\(index)",
                "source_language": step.direction.source.id,
                "target_language": step.direction.target.id
            ])
            startPhrase(step.direction)
            try? await Task.sleep(nanoseconds: 1_500_000_000)

            do {
                guard let url = Bundle.main.url(
                    forResource: step.clip.resourceName,
                    withExtension: "wav",
                    subdirectory: "SmokeAudio"
                ) else {
                    diagnostics.event("hold_test.audio.failed", fields: [
                        "clip": step.clip.resourceName,
                        "direction": step.directionName,
                        "reason": "missing_resource"
                    ])
                    stopPhrase()
                    continue
                }

                let pcm16 = try FileAudioChunkSource.loadPCM16(from: url)
                let analysis = try await player.playPCM16(
                    pcm16,
                    gain: Float(settings.spokenOutputGain),
                    keepsInputActive: true
                )
                var fields = analysis.diagnosticFields
                fields["bytes"] = "\(pcm16.count)"
                fields["clip"] = step.clip.resourceName
                fields["direction"] = step.directionName
                fields["index"] = "\(index)"
                fields["source_language"] = step.direction.source.id
                fields["target_language"] = step.direction.target.id
                fields.merge(PCMPlayer.audioSessionDiagnosticFields()) { current, _ in current }
                diagnostics.event("hold_test.audio.played", fields: fields)
            } catch {
                diagnostics.event("hold_test.audio.failed", fields: [
                    "clip": step.clip.resourceName,
                    "direction": step.directionName,
                    "error": error.localizedDescription
                ])
            }

            try? await Task.sleep(nanoseconds: 700_000_000)
            stopPhrase()
            let finished = await waitForHoldTestPhraseToFinish()
            diagnostics.event("hold_test.audio.direction_completed", fields: [
                "direction": step.directionName,
                "finished": "\(finished)",
                "index": "\(index)",
                "source_language": step.direction.source.id,
                "target_language": step.direction.target.id
            ])
            if index < steps.count - 1 {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
            }
        }

        diagnostics.event("hold_test.audio.completed")
    }

    private func holdTestAudioSteps() -> [HoldTestAudioStep] {
        let names = (launchConfiguration.holdTestDirections ?? "source,target")
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }

        return names.compactMap { name in
            switch name {
            case "source", "sourcespeaker":
                let direction = settings.sourceSpeakerPhraseDirection
                return HoldTestAudioStep(
                    directionName: "source",
                    direction: direction,
                    clip: holdTestAudioClip(for: direction.source.id)
                )
            case "target", "targetspeaker":
                let direction = settings.targetSpeakerPhraseDirection
                return HoldTestAudioStep(
                    directionName: "target",
                    direction: direction,
                    clip: holdTestAudioClip(for: direction.source.id)
                )
            default:
                return nil
            }
        }
    }

    private func holdTestAudioClip(for languageID: String) -> SpeakerTestAudioClip {
        switch languageID {
        case "ja":
            SpeakerTestAudioClip(resourceName: "japanese", languageID: "ja")
        case "en":
            SpeakerTestAudioClip(resourceName: "english-1", languageID: "en")
        default:
            SpeakerTestAudioClip(resourceName: "english-1", languageID: "en")
        }
    }

    private func waitForHoldTestPhraseToFinish(timeout: TimeInterval = 14) async -> Bool {
        let startedAt = Date()
        while phraseSessionID != nil || isPhraseRecording || phraseFinishTask != nil {
            if Date().timeIntervalSince(startedAt) >= timeout {
                return false
            }
            try? await Task.sleep(nanoseconds: 200_000_000)
        }
        return true
    }

    private func scheduleSpeakerTestAudioIfNeeded() {
        guard launchConfiguration.speakerTestAudioEnabled,
              speakerTestAudioTask == nil
        else {
            return
        }

        speakerTestAudioTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard !Task.isCancelled else { return }
            await self?.playSpeakerTestAudioSequence()
        }
    }

    private func scheduleSpeechTestIfNeeded() {
        guard let text = launchConfiguration.speechTestText?.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty,
              speechTestTask == nil
        else { return }

        speechTestTask = Task { @MainActor [weak self] in
            defer { self?.speechTestTask = nil }
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            guard !Task.isCancelled, let self, self.connectionState.isActive else { return }
            let repeatCount = self.launchConfiguration.speechTestRepeatCount

            for iteration in 1...repeatCount {
                guard !Task.isCancelled, self.connectionState.isActive else { return }
                self.diagnostics.event("speech.test.triggered", fields: [
                    "iteration": "\(iteration)",
                    "repeat_count": "\(repeatCount)",
                    "text_length": "\(text.count)"
                ])
                self.speak(text)

                while self.speechTask != nil, !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 100_000_000)
                }
                if iteration < repeatCount {
                    try? await Task.sleep(nanoseconds: 750_000_000)
                }
            }

            self.diagnostics.event("speech.test.completed", fields: [
                "repeat_count": "\(repeatCount)"
            ])
        }
    }

    private func playSpeakerTestAudioSequence() async {
        let sequence = SpeakerTestAudioClip.sequence(named: launchConfiguration.speakerTestAudioSequence)
        speakerTestAudioCompletedAt = nil
        diagnostics.event("speaker_test.audio.started", fields: [
            "clip_count": "\(sequence.clips.count)",
            "sequence": sequence.name
        ])
        let interClipDelayNanoseconds: UInt64 = sequence.clips.count <= 3
            ? 4_000_000_000
            : 1_500_000_000
        defer {
            speakerTestAudioTask = nil
        }

        for (index, clip) in sequence.clips.enumerated() {
            guard !Task.isCancelled else {
                diagnostics.event("speaker_test.audio.cancelled")
                return
            }
            guard connectionState.isActive else {
                diagnostics.event("speaker_test.audio.skipped", fields: ["reason": "not_listening"])
                return
            }

            do {
                guard let url = Bundle.main.url(
                    forResource: clip.resourceName,
                    withExtension: "wav",
                    subdirectory: "SmokeAudio"
                ) else {
                    diagnostics.event("speaker_test.audio.failed", fields: [
                        "clip": clip.resourceName,
                        "reason": "missing_resource"
                    ])
                    continue
                }

                let pcm16 = try FileAudioChunkSource.loadPCM16(from: url)
                let analysis = try await player.playPCM16(
                    pcm16,
                    gain: Float(settings.spokenOutputGain),
                    keepsInputActive: true
                )
                var fields = analysis.diagnosticFields
                fields["bytes"] = "\(pcm16.count)"
                fields["clip"] = clip.resourceName
                fields["index"] = "\(index)"
                fields["language"] = clip.languageID
                fields["quality"] = clip.quality ?? ""
                fields["sequence"] = sequence.name
                fields.merge(PCMPlayer.audioSessionDiagnosticFields()) { current, _ in current }
                diagnostics.event("speaker_test.audio.played", fields: fields)
            } catch {
                diagnostics.event("speaker_test.audio.failed", fields: [
                    "clip": clip.resourceName,
                    "error": error.localizedDescription
                ])
            }

            if index < sequence.clips.count - 1 {
                try? await Task.sleep(nanoseconds: interClipDelayNanoseconds)
            }
        }

        speakerTestAudioCompletedAt = dateProvider()
        diagnostics.event("speaker_test.audio.completed", fields: ["sequence": sequence.name])
    }

    private func runSpeechDumpIfNeeded() {
        guard let text = launchConfiguration.speechDumpText?.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty
        else {
            return
        }

        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 500_000_000)
            await self?.dumpSpeechSample(text)
        }
    }

    private func dumpSpeechSample(_ text: String) async {
        guard let apiKey = currentAPIKey() else {
            diagnostics.event("speech.dump.skipped", fields: ["reason": "missing_api_key"])
            return
        }

        do {
            let audio = try await httpService.speech(
                text: text,
                apiKey: apiKey,
                voice: settings.ttsVoice,
                speed: settings.ttsSpeed
            )
            let analysis = PCMPlayer.playbackAnalysis(
                forPCM16: audio,
                requestedGain: Float(settings.spokenOutputGain)
            )
            writeSpokenAudioDump(audio, eventName: "speech.dump", analysis: analysis)

            var fields = analysis.diagnosticFields
            fields["bytes"] = "\(audio.count)"
            fields["text_length"] = "\(text.count)"
            diagnostics.event("speech.dump.completed", fields: fields)
        } catch {
            diagnostics.event("speech.dump.failed", fields: [
                "error": error.localizedDescription
            ])
        }
    }

    private func writeSpokenAudioDump(
        _ audio: Data,
        eventName: String,
        analysis: PCMPlaybackAnalysis
    ) {
        guard let directory = launchConfiguration.spokenAudioDumpDirectory,
              !directory.isEmpty
        else {
            return
        }

        do {
            let directoryURL = URL(fileURLWithPath: directory, isDirectory: true)
            try FileManager.default.createDirectory(
                at: directoryURL,
                withIntermediateDirectories: true
            )

            let safeEventName = eventName
                .replacingOccurrences(of: ".", with: "-")
                .replacingOccurrences(of: "/", with: "-")
            let timestamp = Int(Date().timeIntervalSince1970 * 1000)
            let baseURL = directoryURL
                .appendingPathComponent("\(timestamp)-\(safeEventName)", isDirectory: false)
            let rawPCMURL = baseURL.appendingPathExtension("raw.pcm")
            let rawWAVURL = baseURL.appendingPathExtension("raw.wav")
            let boostedPCMURL = baseURL.appendingPathExtension("boosted.pcm")
            let boostedWAVURL = baseURL.appendingPathExtension("boosted.wav")
            let metadataURL = baseURL.appendingPathExtension("json")

            let boostedAudio = PCMPlayer.processedPCM16Data(
                fromPCM16: audio,
                gain: analysis.effectiveGain
            )

            try audio.write(to: rawPCMURL)
            try PCMPlayer.wavData(fromPCM16: audio).write(to: rawWAVURL)
            try boostedAudio.write(to: boostedPCMURL)
            try PCMPlayer.wavData(fromPCM16: boostedAudio).write(to: boostedWAVURL)

            var metadata: [String: Any] = analysis.diagnosticFields
            metadata["bytes"] = audio.count
            metadata["boosted_bytes"] = boostedAudio.count
            metadata["event"] = eventName
            metadata["raw_pcm_path"] = rawPCMURL.path
            metadata["raw_wav_path"] = rawWAVURL.path
            metadata["boosted_pcm_path"] = boostedPCMURL.path
            metadata["boosted_wav_path"] = boostedWAVURL.path
            let metadataData = try JSONSerialization.data(
                withJSONObject: metadata,
                options: [.prettyPrinted, .sortedKeys]
            )
            try metadataData.write(to: metadataURL)

            diagnostics.event("spoken_audio.dumped", fields: [
                "boosted_wav": boostedWAVURL.path,
                "event_name": eventName,
                "metadata": metadataURL.path,
                "raw_wav": rawWAVURL.path
            ])
        } catch {
            diagnostics.event("spoken_audio.dump_failed", fields: [
                "error": error.localizedDescription,
                "event_name": eventName
            ])
        }
    }

    private func applyLiveTopology(apiKey: String, reason: String) async throws {
        let desired = desiredLiveDescriptors()
        let current = Set(liveSessions.keys)
        let recyclesExisting = LiveTopology.recyclesExistingSessions(for: reason)
        let toClose = LiveTopology.descriptorsToClose(
            current: current,
            desired: desired,
            recyclesExisting: recyclesExisting
        )
        let toOpen = LiveTopology.descriptorsToOpen(
            current: current,
            desired: desired,
            recyclesExisting: recyclesExisting
        )

        diagnostics.event("listen.topology.apply", fields: [
            "close_count": "\(toClose.count)",
            "open_count": "\(toOpen.count)",
            "reason": reason,
            "recycles_existing": "\(recyclesExisting)"
        ])

        for descriptor in toClose {
            try Task.checkCancellation()
            await closeLiveSession(descriptor)
        }
        try Task.checkCancellation()
        if recyclesExisting {
            resetLiveSessionState()
        }

        for descriptor in toOpen {
            sideConnectionStates[descriptor.side] = .connecting
        }

        for descriptor in toOpen {
            try Task.checkCancellation()
            do {
                try await openLiveSession(descriptor, apiKey: apiKey)
            } catch {
                try Task.checkCancellation()
                if descriptor.kind == .translation {
                    diagnostics.event("live.translation.open_failed", fields: [
                        "error": error.localizedDescription,
                        "side": descriptor.side.rawValue,
                        "target_language": descriptor.targetLanguageID
                    ])
                    scheduleTranslationSidecarReconnect(
                        descriptor: descriptor,
                        reason: "open_failed",
                        errorDescription: error.localizedDescription
                    )
                } else {
                    throw error
                }
            }
        }
    }

    private func openLiveSession(_ descriptor: LiveSessionDescriptor, apiKey: String) async throws {
        try Task.checkCancellation()
        guard liveSessions[descriptor] == nil, desiredLiveDescriptors().contains(descriptor) else { return }
        let client = OpenAIRealtimeClient(
            apiKey: apiKey,
            mode: liveMode(for: descriptor),
            diagnostics: diagnostics
        )
        let stream = try await client.connect()
        guard !Task.isCancelled, connectionState.isActive, !isLiveInputFinished,
              desiredLiveDescriptors().contains(descriptor), liveSessions[descriptor] == nil else {
            await client.disconnect()
            try Task.checkCancellation()
            return
        }
        let sessionID = UUID()
        let receiveTask = Task {
            await consumeLiveTranscription(
                from: stream,
                descriptor: descriptor,
                sessionID: sessionID
            )
        }
        liveSessions[descriptor] = LiveSession(
            descriptor: descriptor,
            client: client,
            receiveTask: receiveTask,
            sessionID: sessionID
        )
        diagnostics.event("listen.session.opened", fields: [
            "kind": descriptor.kind.rawValue,
            "side": descriptor.side.rawValue,
            "source_language": descriptor.sourceLanguageID,
            "target_language": descriptor.targetLanguageID
        ])
    }

    private func closeLiveSession(_ descriptor: LiveSessionDescriptor) async {
        guard let session = liveSessions.removeValue(forKey: descriptor) else { return }
        if liveSpeechOutput.plays(descriptor) { liveOutputPlayer.stopLive() }
        liveFirstTranscriptLogged.remove(descriptor)
        liveTranslationFrameBuffers.removeValue(forKey: descriptor)
        if descriptor.kind != .transcription { await session.client.finishInput() }
        session.receiveTask.cancel()
        await session.client.disconnect()
        diagnostics.event("listen.session.closed", fields: [
            "kind": descriptor.kind.rawValue,
            "side": descriptor.side.rawValue,
            "source_language": descriptor.sourceLanguageID,
            "target_language": descriptor.targetLanguageID
        ])
    }

    private func disconnectLiveSessions() async {
        let descriptors = Array(liveSessions.keys)
        for descriptor in descriptors {
            guard !Task.isCancelled else { return }
            await closeLiveSession(descriptor)
        }
    }

    private func desiredLiveDescriptors() -> [LiveSessionDescriptor] {
        LiveTopology.descriptors(
            for: settings.conversationMode,
            sourceLanguageID: settings.sourceLanguageID,
            targetLanguageID: settings.targetLanguageID,
            interpreter: liveSpeechOutput == .interpreter
        )
    }

    private func liveMode(for descriptor: LiveSessionDescriptor) -> RealtimeMode {
        switch descriptor.kind {
        case .interpreter:
            .interpreter(source: LanguageOption.option(for: descriptor.sourceLanguageID).name,
                         target: LanguageOption.option(for: descriptor.targetLanguageID).name,
                         context: settings.conversationContext, terms: settings.transcriptionKeywords)
        case .transcription:
            .transcription(
                RealtimeTranscriptionConfiguration(
                    model: OpenAIModels.liveTranscription,
                    languages: [descriptor.sourceLanguageID, descriptor.targetLanguageID],
                    prompt: settings.conversationContext,
                    keywords: settings.transcriptionKeywords,
                    manualTurnDetection: liveTranscriptionUsesManualTurnDetection,
                    delay: "low",
                    includeLogprobs: true,
                    noiseReduction: "far_field"
                )
            )
        case .translation:
            .translation(
                model: OpenAIModels.liveTranslation,
                targetLanguageID: descriptor.targetLanguageID
            )
        }
    }

    private func liveConfigurationChanged(reason: String) {
        liveOutputPlayer.stopLive()
        if liveSpeechOutput == .interpreter && settings.sourceLanguageID == settings.targetLanguageID {
            interpreterMuted = false
            liveSpeechOutput = .silent
        }
        if case .language(let id) = liveSpeechOutput,
           ![settings.sourceLanguageID, settings.targetLanguageID].contains(id) {
            setLiveSpeechOutput(.silent)
        }
        guard connectionState.isActive else {
            resetSideConnectionStates(to: .disconnected)
            return
        }

        guard let apiKey = currentAPIKey() else {
            hasAPIKey = false
            failConnection("Missing OpenAI API key.", serious: true)
            return
        }

        finishLivePhrases(reason: reason)
        reconnectTask?.cancel()
        reconnectTask = nil
        connectionState = .connecting

        configureListening(apiKey: apiKey, reason: reason)
    }

    private func configureListening(apiKey: String, reason: String) {
        configurationTask?.cancel()
        configurationTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                try Task.checkCancellation()
                try await applyLiveTopology(apiKey: apiKey, reason: reason)
                try Task.checkCancellation()
                guard connectionState.isActive, !isLiveInputFinished else { return }
                if !audioInput.isRunning, !isAudioInputPausedForSpokenPlayback {
                    try startAudioInput()
                }
                connectionState = .listening
                markDesiredSides(.listening)
                startLiveHealthMonitorIfNeeded()
                if reason == "start" {
                    diagnostics.event("listen.started")
                    scheduleSpeakerTestAudioIfNeeded()
                    scheduleSpeechTestIfNeeded()
                }
            } catch {
                guard !Task.isCancelled else { return }
                handleLiveConnectionFailure(error, reason: reason)
            }
        }
    }

    private func markDesiredSides(_ state: ConnectionState) {
        for side in ConversationSide.allCases {
            sideConnectionStates[side] = settings.conversationMode == .twoPerson || side == .sourceSpeaker
                ? state
                : .disconnected
        }
    }

    private func resetSideConnectionStates(to state: ConnectionState) {
        for side in ConversationSide.allCases {
            sideConnectionStates[side] = state
        }
    }

    private func handleLiveConnectionFailure(_ error: Error, reason: String) {
        if ListenerErrorClassifier.isSerious(error: error) {
            failConnection(error.localizedDescription, serious: true)
            stopListening(resetState: false)
            return
        }

        scheduleLiveReconnect(reason: reason, errorDescription: error.localizedDescription)
    }

    private func handleLiveStreamEnded(
        reason: String,
        descriptor: LiveSessionDescriptor,
        error: Error?,
        sessionID: UUID? = nil
    ) {
        guard isCurrentLiveSession(descriptor: descriptor, sessionID: sessionID) else { return }

        var fields: [String: String] = [
            "kind": descriptor.kind.rawValue,
            "reason": reason,
            "side": descriptor.side.rawValue
        ]
        if let error {
            fields["error"] = error.localizedDescription
        }
        diagnostics.event("live.stream.ended", fields: fields)

        if let error {
            if descriptor.kind == .translation {
                scheduleTranslationSidecarReconnect(
                    descriptor: descriptor,
                    reason: reason,
                    errorDescription: error.localizedDescription
                )
                return
            }
            handleLiveConnectionFailure(error, reason: reason)
            return
        }

        guard !isLiveInputFinished else {
            diagnostics.event("live.stream.finished_after_input", fields: [
                "reason": reason,
                "side": descriptor.side.rawValue
            ])
            return
        }

        if descriptor.kind == .translation {
            scheduleTranslationSidecarReconnect(
                descriptor: descriptor,
                reason: reason,
                errorDescription: nil
            )
        } else {
            scheduleLiveReconnect(reason: reason, errorDescription: nil)
        }
    }

    private func handleLiveRealtimeError(_ event: RealtimeEvent, descriptor: LiveSessionDescriptor) {
        let message = event.errorMessage ?? "Realtime session error."
        let code = event.error?.code ?? event.code ?? ""
        diagnostics.event("live.server_error", fields: [
            "code": code,
            "error": message,
            "side": descriptor.side.rawValue
        ])
        if descriptor.kind == .translation {
            scheduleTranslationSidecarReconnect(
                descriptor: descriptor,
                reason: "server_error",
                errorDescription: message
            )
            return
        }
        if event.rejectsTurnDetection, !liveTranscriptionUsesManualTurnDetection {
            activateManualTranscriptionFallback(descriptor: descriptor, message: message)
            return
        }
        if ListenerErrorClassifier.isSerious(message: message, code: code) {
            failConnection(message, serious: true)
            stopListening(resetState: false)
            return
        }

        scheduleLiveReconnect(reason: "server_error", errorDescription: message)
    }

    private func activateManualTranscriptionFallback(
        descriptor: LiveSessionDescriptor,
        message: String
    ) {
        liveTranscriptionUsesManualTurnDetection = true
        resetManualTranscriptionBoundaryState()
        diagnostics.event("live.transcription.server_vad_unavailable", fields: [
            "error": message,
            "fallback": "continuous_audio_client_commit"
        ])

        Task { @MainActor [weak self] in
            guard let self,
                  self.connectionState.isActive,
                  !self.isLiveInputFinished,
                  let apiKey = self.currentAPIKey()
            else { return }

            await self.closeLiveSession(descriptor)
            do {
                try await self.openLiveSession(descriptor, apiKey: apiKey)
                let replayByteCount = min(
                    self.recoveryAudioBuffer.count,
                    Int(PCMConverter.targetSampleRate) * MemoryLayout<Int16>.size * 2
                )
                if let session = self.liveSessions[descriptor], replayByteCount > 0 {
                    let replay = Data(self.recoveryAudioBuffer.suffix(replayByteCount))
                    try await session.client.sendAudio(replay)
                    self.manualTranscriptionPendingByteCount += replay.count
                }
                self.diagnostics.event("live.transcription.manual_fallback_ready", fields: [
                    "replayed_audio_bytes": "\(replayByteCount)"
                ])
            } catch {
                self.handleLiveConnectionFailure(error, reason: "server_vad_fallback")
            }
        }
    }

    private func scheduleTranslationSidecarReconnect(
        descriptor: LiveSessionDescriptor,
        reason: String,
        errorDescription: String?
    ) {
        guard connectionState.isActive,
              !isLiveInputFinished,
              translationReconnectTasks[descriptor] == nil
        else { return }

        diagnostics.event("live.translation.reconnect.scheduled", fields: [
            "error": errorDescription ?? "",
            "reason": reason,
            "side": descriptor.side.rawValue,
            "target_language": descriptor.targetLanguageID
        ])
        translationReconnectTasks[descriptor] = Task { @MainActor [weak self] in
            guard let self else { return }
            var retryError: String?
            defer {
                self.translationReconnectTasks[descriptor] = nil
                if let retryError {
                    self.scheduleTranslationSidecarReconnect(
                        descriptor: descriptor,
                        reason: "retry_failed",
                        errorDescription: retryError
                    )
                }
            }
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            guard !Task.isCancelled,
                  self.connectionState.isActive,
                  !self.isLiveInputFinished,
                  self.desiredLiveDescriptors().contains(descriptor),
                  let apiKey = self.currentAPIKey()
            else { return }

            await self.closeLiveSession(descriptor)
            do {
                try await self.openLiveSession(descriptor, apiKey: apiKey)
                self.diagnostics.event("live.translation.reconnect.succeeded", fields: [
                    "side": descriptor.side.rawValue,
                    "target_language": descriptor.targetLanguageID
                ])
            } catch {
                self.diagnostics.event("live.translation.reconnect.failed", fields: [
                    "error": error.localizedDescription,
                    "side": descriptor.side.rawValue,
                    "target_language": descriptor.targetLanguageID
                ])
                retryError = error.localizedDescription
            }
        }
    }

    private func handlePhraseConnectionFailure(_ error: Error) {
        diagnostics.event("phrase.failed", fields: ["error": error.localizedDescription])
        if ListenerErrorClassifier.isSerious(error: error) {
            failConnection(error.localizedDescription, serious: true)
            stopListening(resetState: false)
            return
        }

        guard let sessionID = phraseSessionID else { return }
        Task { @MainActor [weak self] in
            await self?.endPhrasePlayback(sessionID: sessionID)
        }
    }

    private func handlePhraseRealtimeError(_ event: RealtimeEvent) {
        let message = event.errorMessage ?? "Phrase realtime session error."
        let code = event.error?.code ?? event.code ?? ""
        diagnostics.event("phrase.server_error", fields: [
            "code": code,
            "error": message
        ])

        if ListenerErrorClassifier.isSerious(message: message, code: code) {
            failConnection(message, serious: true)
            stopListening(resetState: false)
            return
        }

        guard let sessionID = phraseSessionID else { return }
        Task { @MainActor [weak self] in
            await self?.endPhrasePlayback(sessionID: sessionID)
        }
    }

    private func scheduleLiveReconnect(reason: String, errorDescription: String?) {
        guard connectionState.isActive else {
            diagnostics.event("listen.reconnect.skipped", fields: [
                "reason": reason,
                "state": connectionState.title
            ])
            return
        }

        guard !isLiveInputFinished else {
            diagnostics.event("listen.reconnect.skipped", fields: [
                "reason": reason,
                "state": "input_finished"
            ])
            return
        }

        guard reconnectTask == nil else {
            diagnostics.event("listen.reconnect.skipped", fields: [
                "reason": reason,
                "state": "already_scheduled"
            ])
            return
        }

        diagnostics.event("listen.reconnect.scheduled", fields: [
            "error": errorDescription ?? "",
            "reason": reason
        ])
        connectionState = .reconnecting
        markDesiredSides(.reconnecting)
        reconnectTask = Task { @MainActor [weak self] in
            await self?.runLiveReconnectLoop(initialReason: reason)
        }
    }

    private func runLiveReconnectLoop(initialReason: String) async {
        while !Task.isCancelled {
            guard connectionState.isActive, !isLiveInputFinished else {
                reconnectTask = nil
                return
            }

            reconnectAttempt += 1
            let attempt = reconnectAttempt
            let delay = reconnectDelayNanoseconds(for: attempt)
            diagnostics.event("listen.reconnect.attempt", fields: [
                "attempt": "\(attempt)",
                "delay_ms": "\(delay / 1_000_000)",
                "reason": initialReason
            ])
            try? await Task.sleep(nanoseconds: delay)
            if Task.isCancelled { break }

            await disconnectLiveSessions()
            guard !Task.isCancelled else { return }
            guard let apiKey = currentAPIKey() else {
                hasAPIKey = false
                failConnection("Missing OpenAI API key.", serious: true)
                stopListening(resetState: false)
                reconnectTask = nil
                return
            }

            do {
                try await applyLiveTopology(apiKey: apiKey, reason: "reconnect")
                guard !Task.isCancelled else { return }
                if !audioInput.isRunning {
                    try startAudioInput()
                }
                connectionState = .listening
                markDesiredSides(.listening)
                startLiveHealthMonitorIfNeeded()
                diagnostics.event("listen.reconnect.succeeded", fields: [
                    "attempt": "\(attempt)"
                ])
                reconnectAttempt = 0
                reconnectTask = nil
                return
            } catch {
                guard !Task.isCancelled else { return }
                await disconnectLiveSessions()
                guard !Task.isCancelled else { return }
                if ListenerErrorClassifier.isSerious(error: error) {
                    failConnection(error.localizedDescription, serious: true)
                    stopListening(resetState: false)
                    reconnectTask = nil
                    return
                }

                diagnostics.event("listen.reconnect.failed", fields: [
                    "attempt": "\(attempt)",
                    "error": error.localizedDescription
                ])
            }
        }

        reconnectTask = nil
    }

    private func reconnectDelayNanoseconds(for attempt: Int) -> UInt64 {
        let delays: [UInt64] = [
            500_000_000,
            1_000_000_000,
            2_000_000_000,
            4_000_000_000,
            Self.maxReconnectDelayNanoseconds
        ]
        return delays[min(max(attempt - 1, 0), delays.count - 1)]
    }

    private func finishLivePhrases(reason: String) {
        let provisionalCount = entries.filter { !$0.isFinal && !$0.isPhrase }.count
        if provisionalCount > 0 {
            diagnostics.event("live.provisional.retained", fields: [
                "count": "\(provisionalCount)",
                "reason": reason
            ])
            scheduleReconciliation()
        }
    }

    private func bumpTranscriptRevision() {
        transcriptRevision += 1
        captureConversationLogSnapshot(debounced: true)
    }

    private func captureConversationLogSnapshot(debounced: Bool) {
        guard settings.conversationLoggingEnabled else { return }

        let snapshotEntries = loggableTranscriptEntries()
        guard !snapshotEntries.isEmpty || activeConversationLogSession != nil else { return }

        var session = activeConversationLogSession ?? ConversationLogSession(
            startedAt: snapshotEntries.first?.createdAt ?? Date()
        )
        session.updatedAt = Date()
        session.entries = mergedConversationLogEntries(
            current: session.entries,
            snapshot: snapshotEntries
        )
        activeConversationLogSession = session

        if debounced {
            scheduleConversationLogSave()
        } else {
            persistConversationLogNow()
        }
    }

    private func scheduleConversationLogSave() {
        conversationLogSaveTask?.cancel()
        conversationLogSaveTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 450_000_000)
            guard !Task.isCancelled else { return }
            self?.persistConversationLogNow()
        }
    }

    private func persistConversationLogNow() {
        conversationLogSaveTask?.cancel()
        conversationLogSaveTask = nil
        guard let session = activeConversationLogSession else { return }

        do {
            try conversationLogStore.upsert(session)
            refreshConversationLogs()
        } catch {
            diagnostics.event("conversation_logs.save_failed", fields: [
                "error": error.localizedDescription,
                "id": session.id.uuidString
            ])
        }
    }

    private func loggableTranscriptEntries() -> [TranscriptEntry] {
        (entries + finalizedPhrasePreviewEntries()).filter { entry in
            entry.isFinal && entry.text.unicodeScalars.contains {
                CharacterSet.letters.contains($0) || CharacterSet.decimalDigits.contains($0)
            }
        }
    }

    private func mergedConversationLogEntries(
        current: [TranscriptEntry],
        snapshot: [TranscriptEntry]
    ) -> [TranscriptEntry] {
        ConversationLogSession.mergedEntriesMirroringActiveSnapshot(
            current: current,
            snapshot: snapshot,
            retainedEntryIDs: retainedConversationLogEntryIDs
        )
    }

    private func installInjectedAPIKeyIfNeeded() {
        let trimmed = launchConfiguration.injectedAPIKey?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !trimmed.isEmpty else { return }
        do {
            try keychain.saveAPIKey(trimmed)
        } catch {
            diagnostics.event("keychain.injected_api_key_save_failed", fields: [
                "error": error.localizedDescription
            ])
        }
    }

    private func currentAPIKey() -> String? {
        let injected = launchConfiguration.injectedAPIKey?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !injected.isEmpty {
            return injected
        }

        guard let stored = try? keychain.readAPIKey().trimmingCharacters(in: .whitespacesAndNewlines),
              !stored.isEmpty
        else {
            return nil
        }

        return stored
    }
}
