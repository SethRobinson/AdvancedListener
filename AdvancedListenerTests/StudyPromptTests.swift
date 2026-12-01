import XCTest
@testable import AdvancedListener

final class StudyPromptTests: XCTestCase {
    func testRendersPromptTemplate() {
        let prompt = StudyPromptBuilder.render(
            template: "{{phrase}}|{{source_language}}|{{target_language}}|{{context}}",
            phrase: "勉強",
            sourceLanguage: LanguageOption.option(for: "ja"),
            targetLanguage: LanguageOption.option(for: "en"),
            context: "context"
        )
        XCTAssertEqual(prompt, "勉強|Japanese|English|context")
    }

    func testLaunchConfigurationReadsEnvironment() {
        let configuration = LaunchConfiguration.current(
            environment: [
                "ADVANCED_LISTENER_API_KEY": "sk-test",
                "ADVANCED_LISTENER_AUDIO_FILE": "sample.wav",
                "ADVANCED_LISTENER_AUDIO_CAPTURE_PROFILE": "measurement",
                "ADVANCED_LISTENER_REPLAY_AUDIO": "true",
                "ADVANCED_LISTENER_AUTO_START": "1",
                "ADVANCED_LISTENER_DIAGNOSTIC_LOG": "yes",
                "ADVANCED_LISTENER_SMOKE_LOG": "build/smoke-events.jsonl",
                "ADVANCED_LISTENER_SMOKE_LOG_TEXT": "1",
                "ADVANCED_LISTENER_SPOKEN_AUDIO_DUMP_DIR": "build/audio-dumps",
                "ADVANCED_LISTENER_SPEECH_DUMP_TEXT": "hello",
                "ADVANCED_LISTENER_SPEECH_TEST_TEXT": "speak while listening",
                "ADVANCED_LISTENER_SPEECH_TEST_REPEAT_COUNT": "3",
                "ADVANCED_LISTENER_SPEECH_OUTPUT_MODE": "openAI",
                "ADVANCED_LISTENER_SPEAKER_TEST_AUDIO": "1",
                "ADVANCED_LISTENER_SPEAKER_TEST_AUDIO_SEQUENCE": "one-person-japanese-poor",
                "ADVANCED_LISTENER_HOLD_TEST_AUDIO": "yes",
                "ADVANCED_LISTENER_HOLD_TEST_DIRECTIONS": "source,target",
                "ADVANCED_LISTENER_SOURCE_LANGUAGE": "en",
                "ADVANCED_LISTENER_TARGET_LANGUAGE": "ja",
                "ADVANCED_LISTENER_CONVERSATION_MODE": "twoPerson",
                "ADVANCED_LISTENER_CONVERSATION_CONTEXT": "A dinner disagreement.",
                "ADVANCED_LISTENER_NAMES_TERMS": "Mika, Ken",
                "ADVANCED_LISTENER_KEYCHAIN_SERVICE": "AdvancedListenerSmoke"
            ],
            arguments: ["AdvancedListener"]
        )

        XCTAssertEqual(configuration.injectedAPIKey, "sk-test")
        XCTAssertEqual(configuration.audioFilePath, "sample.wav")
        XCTAssertEqual(configuration.audioCaptureProfile, .measurement)
        XCTAssertTrue(configuration.replayAudioFile)
        XCTAssertTrue(configuration.autoStartListening)
        XCTAssertTrue(configuration.diagnosticLogEnabled)
        XCTAssertEqual(configuration.smokeLogPath, "build/smoke-events.jsonl")
        XCTAssertTrue(configuration.smokeLogTextEnabled)
        XCTAssertEqual(configuration.spokenAudioDumpDirectory, "build/audio-dumps")
        XCTAssertEqual(configuration.speechDumpText, "hello")
        XCTAssertEqual(configuration.speechTestText, "speak while listening")
        XCTAssertEqual(configuration.speechTestRepeatCount, 3)
        XCTAssertEqual(configuration.speechOutputMode, .openAI)
        XCTAssertTrue(configuration.speakerTestAudioEnabled)
        XCTAssertEqual(configuration.speakerTestAudioSequence, "one-person-japanese-poor")
        XCTAssertTrue(configuration.holdTestAudioEnabled)
        XCTAssertEqual(configuration.holdTestDirections, "source,target")
        XCTAssertEqual(configuration.sourceLanguageID, "en")
        XCTAssertEqual(configuration.targetLanguageID, "ja")
        XCTAssertEqual(configuration.conversationMode, .twoPerson)
        XCTAssertEqual(configuration.conversationContext, "A dinner disagreement.")
        XCTAssertEqual(configuration.namesAndTerms, "Mika, Ken")
        XCTAssertEqual(configuration.keychainService, "AdvancedListenerSmoke")
    }

    func testLaunchConfigurationReadsArguments() {
        let configuration = LaunchConfiguration.current(
            environment: [:],
            arguments: [
                "AdvancedListener",
                "--advanced-listener-api-key=sk-arg",
                "--advanced-listener-audio-file",
                "argument.wav",
                "--advanced-listener-audio-capture-profile=voice-chat",
                "--advanced-listener-auto-start",
                "--advanced-listener-diagnostic-log",
                "--advanced-listener-smoke-log=build/arg-smoke.jsonl",
                "--advanced-listener-smoke-log-text",
                "--advanced-listener-spoken-audio-dump-dir",
                "build/arg-audio-dumps",
                "--advanced-listener-speech-dump-text=hello from args",
                "--advanced-listener-speech-test-text=speak from args",
                "--advanced-listener-speech-test-repeat-count=9",
                "--advanced-listener-speech-output-mode=onDevice",
                "--advanced-listener-speaker-test-audio",
                "--advanced-listener-speaker-test-audio-sequence",
                "onePersonJapanesePoor",
                "--advanced-listener-hold-test-audio",
                "--advanced-listener-hold-test-directions=target",
                "--advanced-listener-source-language=en",
                "--advanced-listener-target-language",
                "ja",
                "--advanced-listener-conversation-mode=twoPerson",
                "--advanced-listener-conversation-context=A restaurant disagreement.",
                "--advanced-listener-names-terms",
                "Mika, Ken"
            ]
        )

        XCTAssertEqual(configuration.injectedAPIKey, "sk-arg")
        XCTAssertEqual(configuration.audioFilePath, "argument.wav")
        XCTAssertEqual(configuration.audioCaptureProfile, .voiceChat)
        XCTAssertFalse(configuration.replayAudioFile)
        XCTAssertTrue(configuration.autoStartListening)
        XCTAssertTrue(configuration.diagnosticLogEnabled)
        XCTAssertEqual(configuration.smokeLogPath, "build/arg-smoke.jsonl")
        XCTAssertTrue(configuration.smokeLogTextEnabled)
        XCTAssertEqual(configuration.spokenAudioDumpDirectory, "build/arg-audio-dumps")
        XCTAssertEqual(configuration.speechDumpText, "hello from args")
        XCTAssertEqual(configuration.speechTestText, "speak from args")
        XCTAssertEqual(configuration.speechTestRepeatCount, 5)
        XCTAssertEqual(configuration.speechOutputMode, .onDevice)
        XCTAssertTrue(configuration.speakerTestAudioEnabled)
        XCTAssertEqual(configuration.speakerTestAudioSequence, "onePersonJapanesePoor")
        XCTAssertTrue(configuration.holdTestAudioEnabled)
        XCTAssertEqual(configuration.holdTestDirections, "target")
        XCTAssertEqual(configuration.sourceLanguageID, "en")
        XCTAssertEqual(configuration.targetLanguageID, "ja")
        XCTAssertEqual(configuration.conversationMode, .twoPerson)
        XCTAssertEqual(configuration.conversationContext, "A restaurant disagreement.")
        XCTAssertEqual(configuration.namesAndTerms, "Mika, Ken")
        XCTAssertEqual(configuration.keychainService, KeychainStore.defaultService)
    }

    func testDiagnosticLoggerKeepsImportantRecentLinesWhenFileLoggingDisabled() throws {
        let configuration = LaunchConfiguration.current(
            environment: [:],
            arguments: ["AdvancedListener"]
        )
        let logger = DiagnosticLogger(configuration: configuration)

        logger.event("live.transcript.delta", fields: ["kind": "routine"])
        logger.event("connection.failed", fields: ["kind": "unit"])

        let lines = logger.recentLogLines()
        XCTAssertEqual(lines.count, 1)
        XCTAssertTrue(lines[0].contains(#""event":"connection.failed""#))
        XCTAssertTrue(lines[0].contains(#""kind":"unit""#))
    }

    func testDiagnosticLoggerKeepsLanguageMismatchWarnings() throws {
        let configuration = LaunchConfiguration.current(
            environment: [:],
            arguments: ["AdvancedListener"]
        )
        let logger = DiagnosticLogger(configuration: configuration)

        logger.event("live.language.rejected", fields: ["kind": "routine"])
        logger.event("live.language.mismatch_warning", fields: ["expected_language": "en", "detected_language": "ja"])

        let lines = logger.recentLogLines()
        XCTAssertEqual(lines.count, 1)
        XCTAssertTrue(lines[0].contains(#""event":"live.language.mismatch_warning""#))
        XCTAssertTrue(lines[0].contains(#""detected_language":"ja""#))
    }

    func testDiagnosticLoggerWritesRoutineEventsToSmokeFile() throws {
        let logURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("advanced-listener-\(UUID().uuidString)")
            .appendingPathExtension("jsonl")
        defer { try? FileManager.default.removeItem(at: logURL) }

        let configuration = LaunchConfiguration.current(
            environment: [
                "ADVANCED_LISTENER_SMOKE_LOG": logURL.path
            ],
            arguments: ["AdvancedListener"]
        )
        let logger = DiagnosticLogger(configuration: configuration)

        logger.event("live.transcript.delta", fields: ["kind": "routine"])
        logger.event("connection.failed", fields: ["kind": "unit"])

        let contents = try String(contentsOf: logURL, encoding: .utf8)
        XCTAssertTrue(contents.contains(#""event":"live.transcript.delta""#))
        XCTAssertTrue(contents.contains(#""event":"connection.failed""#))
    }

    func testErrorClassifierTreatsAuthenticationAsSerious() {
        XCTAssertTrue(ListenerErrorClassifier.isSerious(
            message: "Incorrect API key provided.",
            code: "invalid_api_key"
        ))
        XCTAssertTrue(ListenerErrorClassifier.isSerious(
            message: "Too many realtime streams are open.",
            code: "rate_limit_exceeded"
        ))
        XCTAssertTrue(ListenerErrorClassifier.isSerious(
            message: "Unknown parameter: 'session.output_modalities'.",
            code: "unknown_parameter"
        ))
        XCTAssertFalse(ListenerErrorClassifier.isSerious(message: "The network connection was lost."))
    }

    func testErrorClassifierTreatsRealtimeHTTP429AsSerious() {
        let error = RealtimeConnectionError(
            mode: "translation",
            operation: "receive",
            eventType: nil,
            underlyingDescription: "bad server response",
            underlyingDomain: NSURLErrorDomain,
            underlyingCode: NSURLErrorBadServerResponse,
            statusCode: 429,
            closeCode: nil,
            closeReason: nil
        )

        XCTAssertTrue(ListenerErrorClassifier.isSerious(error: error))
    }

    @MainActor
    func testConversationSettingsPersistAndClamp() {
        let suiteName = "AdvancedListenerTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = AppSettings(defaults: defaults)
        XCTAssertEqual(settings.conversationMode, .standard)
        XCTAssertFalse(settings.backgroundListeningEnabled)
        XCTAssertTrue(settings.conversationLoggingEnabled)
        XCTAssertEqual(settings.speechOutputMode, .onDevice)
        XCTAssertEqual(settings.ttsSpeed, 1.0)
        XCTAssertEqual(settings.spokenOutputGain, 3.0)
        XCTAssertEqual(settings.transcriptFontSize, 17.0)
        XCTAssertEqual(settings.transcriptLaneSplitRatio, 0.5)
        XCTAssertEqual(settings.transcriptLaneSplitRatio(for: .sourceSpeaker), 0.5)
        XCTAssertEqual(settings.transcriptLaneSplitRatio(for: .targetSpeaker), 0.5)

        settings.conversationMode = .twoPerson
        settings.backgroundListeningEnabled = true
        settings.conversationLoggingEnabled = false
        settings.speechOutputMode = .openAI
        settings.setTTSSpeed(8.0)
        settings.setSpokenOutputGain(8.0)
        settings.setTranscriptFontSize(4.0)
        settings.setTranscriptLaneSplitRatio(2.0)

        XCTAssertEqual(settings.ttsSpeed, 4.0)
        XCTAssertEqual(settings.spokenOutputGain, 5.0)
        XCTAssertEqual(settings.transcriptFontSize, 14.0)
        XCTAssertEqual(settings.transcriptLaneSplitRatio, 0.98)
        XCTAssertEqual(settings.transcriptLaneSplitRatio(for: .sourceSpeaker), 0.98)
        XCTAssertEqual(settings.transcriptLaneSplitRatio(for: .targetSpeaker), 0.98)

        let reloaded = AppSettings(defaults: defaults)
        XCTAssertEqual(reloaded.conversationMode, .twoPerson)
        XCTAssertTrue(reloaded.backgroundListeningEnabled)
        XCTAssertFalse(reloaded.conversationLoggingEnabled)
        XCTAssertEqual(reloaded.speechOutputMode, .openAI)
        XCTAssertEqual(reloaded.ttsSpeed, 4.0)
        XCTAssertEqual(reloaded.spokenOutputGain, 5.0)
        XCTAssertEqual(reloaded.transcriptFontSize, 14.0)
        XCTAssertEqual(reloaded.transcriptLaneSplitRatio, 0.98)
        XCTAssertEqual(reloaded.transcriptLaneSplitRatio(for: .sourceSpeaker), 0.98)
        XCTAssertEqual(reloaded.transcriptLaneSplitRatio(for: .targetSpeaker), 0.98)
    }

    func testEverySupportedLanguageHasARegionalSpeechLocale() {
        let expectedLocales = [
            "ja": "ja-JP",
            "en": "en-US",
            "es": "es-ES",
            "fr": "fr-FR",
            "de": "de-DE",
            "ko": "ko-KR",
            "zh": "zh-CN",
            "pt": "pt-PT",
            "it": "it-IT",
            "hi": "hi-IN",
            "ar": "ar-SA",
            "nl": "nl-NL",
            "pl": "pl-PL"
        ]

        XCTAssertEqual(LanguageOption.supported.count, expectedLocales.count)
        for language in LanguageOption.supported {
            XCTAssertEqual(language.speechLocaleIdentifier, expectedLocales[language.id])
        }
    }

    @MainActor
    func testTranscriptLaneSplitRatiosPersistPerConversationSide() {
        let suiteName = "AdvancedListenerTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = AppSettings(defaults: defaults)
        settings.setTranscriptLaneSplitRatio(0.24, for: .sourceSpeaker)
        settings.setTranscriptLaneSplitRatio(0.76, for: .targetSpeaker)

        XCTAssertEqual(settings.transcriptLaneSplitRatio(for: .sourceSpeaker), 0.24)
        XCTAssertEqual(settings.transcriptLaneSplitRatio(for: .targetSpeaker), 0.76)

        let reloaded = AppSettings(defaults: defaults)
        XCTAssertEqual(reloaded.transcriptLaneSplitRatio(for: .sourceSpeaker), 0.24)
        XCTAssertEqual(reloaded.transcriptLaneSplitRatio(for: .targetSpeaker), 0.76)
    }

    @MainActor
    func testTranscriptLaneSplitRatiosSeedFromLegacyDefault() {
        let suiteName = "AdvancedListenerTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(0.64, forKey: "transcriptLaneSplitRatio")

        let settings = AppSettings(defaults: defaults)
        XCTAssertEqual(settings.transcriptLaneSplitRatio, 0.64)
        XCTAssertEqual(settings.transcriptLaneSplitRatio(for: .sourceSpeaker), 0.64)
        XCTAssertEqual(settings.transcriptLaneSplitRatio(for: .targetSpeaker), 0.64)

        settings.setTranscriptLaneSplitRatio(0.32, for: .sourceSpeaker)

        let reloaded = AppSettings(defaults: defaults)
        XCTAssertEqual(reloaded.transcriptLaneSplitRatio, 0.64)
        XCTAssertEqual(reloaded.transcriptLaneSplitRatio(for: .sourceSpeaker), 0.32)
        XCTAssertEqual(reloaded.transcriptLaneSplitRatio(for: .targetSpeaker), 0.64)
    }

    @MainActor
    func testLaunchConfigurationOverridesInitialConversationSettingsWithoutPersisting() {
        let suiteName = "AdvancedListenerTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set("ja", forKey: "sourceLanguageID")
        defaults.set("en", forKey: "targetLanguageID")
        defaults.set("standard", forKey: "conversationMode")
        defaults.set("onDevice", forKey: "speechOutputMode")

        let launchConfiguration = LaunchConfiguration.current(
            environment: [
                "ADVANCED_LISTENER_SOURCE_LANGUAGE": "en",
                "ADVANCED_LISTENER_TARGET_LANGUAGE": "ja",
                "ADVANCED_LISTENER_CONVERSATION_MODE": "twoPerson",
                "ADVANCED_LISTENER_SPEECH_OUTPUT_MODE": "openAI"
            ],
            arguments: ["AdvancedListener"]
        )
        let overridden = AppSettings(defaults: defaults, launchConfiguration: launchConfiguration)

        XCTAssertEqual(overridden.sourceLanguageID, "en")
        XCTAssertEqual(overridden.targetLanguageID, "ja")
        XCTAssertEqual(overridden.conversationMode, .twoPerson)
        XCTAssertEqual(overridden.speechOutputMode, .openAI)

        let reloaded = AppSettings(defaults: defaults)
        XCTAssertEqual(reloaded.sourceLanguageID, "ja")
        XCTAssertEqual(reloaded.targetLanguageID, "en")
        XCTAssertEqual(reloaded.conversationMode, .standard)
        XCTAssertEqual(reloaded.speechOutputMode, .onDevice)
    }

    @MainActor
    func testSwapLanguages() {
        let suiteName = "AdvancedListenerTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = AppSettings(defaults: defaults)
        XCTAssertEqual(settings.sourceLanguageID, "ja")
        XCTAssertEqual(settings.targetLanguageID, "en")

        settings.swapLanguages()

        XCTAssertEqual(settings.sourceLanguageID, "en")
        XCTAssertEqual(settings.targetLanguageID, "ja")
        XCTAssertEqual(settings.phraseDirections[0].side, .targetSpeaker)
        XCTAssertEqual(settings.phraseDirections[0].source.id, "en")
        XCTAssertEqual(settings.phraseDirections[0].target.id, "ja")
        XCTAssertEqual(settings.phraseDirections[1].side, .sourceSpeaker)
        XCTAssertEqual(settings.phraseDirections[1].source.id, "ja")
        XCTAssertEqual(settings.phraseDirections[1].target.id, "en")
    }

    @MainActor
    func testPhraseDirectionsTranslateTowardSpeakerSide() {
        let suiteName = "AdvancedListenerTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = AppSettings(defaults: defaults)

        XCTAssertEqual(settings.sourceSpeakerPhraseDirection.side, .sourceSpeaker)
        XCTAssertEqual(settings.sourceSpeakerPhraseDirection.source.id, "en")
        XCTAssertEqual(settings.sourceSpeakerPhraseDirection.target.id, "ja")

        XCTAssertEqual(settings.targetSpeakerPhraseDirection.side, .targetSpeaker)
        XCTAssertEqual(settings.targetSpeakerPhraseDirection.source.id, "ja")
        XCTAssertEqual(settings.targetSpeakerPhraseDirection.target.id, "en")
    }

    func testLiveTopologyStandardAndTwoPersonTransitions() {
        let standard = LiveTopology.descriptors(
            for: .standard,
            sourceLanguageID: "ja",
            targetLanguageID: "en"
        )
        XCTAssertEqual(standard.count, 3)
        XCTAssertTrue(standard.allSatisfy { $0.side == .sourceSpeaker })
        XCTAssertEqual(standard.filter { $0.kind == .transcription }.count, 1)
        XCTAssertEqual(standard.filter { $0.kind == .translation }.count, 2)
        XCTAssertEqual(
            Set(standard.filter { $0.kind == .translation }.map(\.targetLanguageID)),
            Set(["en", "ja"])
        )

        let twoPerson = LiveTopology.descriptors(
            for: .twoPerson,
            sourceLanguageID: "ja",
            targetLanguageID: "en"
        )
        XCTAssertEqual(twoPerson.count, 3)
        XCTAssertEqual(twoPerson.filter { $0.kind == .translation && $0.side == .targetSpeaker }.count, 1)

        let toOpen = LiveTopology.descriptorsToOpen(
            current: Set(standard),
            desired: twoPerson
        )
        XCTAssertEqual(toOpen.count, 1)
        XCTAssertEqual(toOpen.first?.kind, .translation)
        XCTAssertEqual(toOpen.first?.side, .targetSpeaker)

        let toClose = LiveTopology.descriptorsToClose(
            current: Set(twoPerson),
            desired: standard
        )
        XCTAssertEqual(toClose, toOpen)
    }

    func testTranscriptTurnSideVisibility() {
        let liveEntry = TranscriptEntry(
            language: LanguageOption.option(for: "ja"),
            text: "こんにちは",
            laneKind: .source,
            speakerSide: .sourceSpeaker
        )
        XCTAssertTrue(liveEntry.isVisible(on: .sourceSpeaker))
        XCTAssertFalse(liveEntry.isVisible(on: .targetSpeaker))

        let heldPhrase = TranscriptEntry(
            language: LanguageOption.option(for: "ja"),
            text: "ありがとう",
            laneKind: .source,
            speakerSide: .targetSpeaker,
            isPhrase: true,
            visibleOnBothSides: true
        )
        XCTAssertTrue(heldPhrase.isVisible(on: .sourceSpeaker))
        XCTAssertTrue(heldPhrase.isVisible(on: .targetSpeaker))
    }

    func testHeldPhraseLaneEntriesRemainIndependentAndVisibleOnBothSides() {
        let sourceEntry = TranscriptEntry(
            language: LanguageOption.option(for: "ja"),
            text: "ありがとう",
            laneKind: .source,
            speakerSide: .targetSpeaker,
            isPhrase: true,
            visibleOnBothSides: true
        )
        let translationEntry = TranscriptEntry(
            language: LanguageOption.option(for: "en"),
            text: "Thank you",
            laneKind: .translation,
            speakerSide: .targetSpeaker,
            isPhrase: true,
            visibleOnBothSides: true
        )

        XCTAssertNotEqual(sourceEntry.id, translationEntry.id)
        XCTAssertEqual(sourceEntry.laneKind, .source)
        XCTAssertEqual(translationEntry.laneKind, .translation)
        XCTAssertTrue(sourceEntry.isVisible(on: .sourceSpeaker))
        XCTAssertTrue(sourceEntry.isVisible(on: .targetSpeaker))
        XCTAssertTrue(translationEntry.isVisible(on: .sourceSpeaker))
        XCTAssertTrue(translationEntry.isVisible(on: .targetSpeaker))
    }

    func testLegacyTurnSynthesizesSeparateLaneEntries() {
        let turn = TranscriptTurn(
            createdAt: Date(timeIntervalSince1970: 100),
            sourceLanguage: LanguageOption.option(for: "ja"),
            targetLanguage: LanguageOption.option(for: "en"),
            sourceText: "こんにちは",
            translatedText: "Hello",
            isFinal: true,
            speakerSide: .sourceSpeaker
        )

        let entries = turn.transcriptEntries
        XCTAssertEqual(entries.count, 2)
        XCTAssertEqual(entries.map(\.laneKind), [.source, .translation])
        XCTAssertEqual(entries.map(\.text), ["こんにちは", "Hello"])
        XCTAssertTrue(entries.allSatisfy(\.isFinal))
    }

    func testConversationLogStorePersistsListsExportsAndDeletes() throws {
        let directoryURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("AdvancedListenerTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directoryURL) }

        let store = ConversationLogStore(directoryURL: directoryURL)
        let sourceEntry = TranscriptEntry(
            createdAt: Date(timeIntervalSince1970: 100),
            language: LanguageOption.option(for: "ja"),
            text: "勉強しています",
            laneKind: .source,
            speakerSide: .targetSpeaker,
            isPhrase: true,
            isFinal: true,
            visibleOnBothSides: true
        )
        let translationEntry = TranscriptEntry(
            createdAt: Date(timeIntervalSince1970: 101),
            language: LanguageOption.option(for: "en"),
            text: "I am studying",
            laneKind: .translation,
            speakerSide: .targetSpeaker,
            isPhrase: true,
            isFinal: true,
            visibleOnBothSides: true
        )
        let session = ConversationLogSession(
            startedAt: Date(timeIntervalSince1970: 100),
            updatedAt: Date(timeIntervalSince1970: 120),
            entries: [sourceEntry, translationEntry]
        )

        try store.upsert(session)

        let loaded = try store.loadSessions()
        XCTAssertEqual(loaded, [session])
        XCTAssertEqual(try store.loadSession(id: session.id), session)

        let text = ConversationLogExport.plainText(for: session)
        XCTAssertTrue(text.contains("勉強しています"))
        XCTAssertTrue(text.contains("I am studying"))

        let jsonData = try ConversationLogExport.jsonData(for: session)
        let decoded = try JSONDecoder.iso8601.decode(ConversationLogSession.self, from: jsonData)
        XCTAssertEqual(decoded, session)

        try store.deleteSession(id: session.id)
        XCTAssertEqual(try store.loadSessions(), [])
    }

    func testConversationLogMergeMirrorsActiveSnapshotAndRetainsOnlyTrimmedFinalEntries() {
        let trimmedEntry = TranscriptEntry(
            createdAt: Date(timeIntervalSince1970: 90),
            language: LanguageOption.option(for: "ja"),
            text: "古い完了文。",
            laneKind: .source,
            speakerSide: .sourceSpeaker,
            isFinal: true
        )
        let staleEntry = TranscriptEntry(
            createdAt: Date(timeIntervalSince1970: 100),
            language: LanguageOption.option(for: "ja"),
            text: "it.",
            laneKind: .source,
            speakerSide: .sourceSpeaker,
            isFinal: true
        )
        let currentEntry = TranscriptEntry(
            createdAt: Date(timeIntervalSince1970: 110),
            language: LanguageOption.option(for: "ja"),
            text: "これは現在の文です。",
            laneKind: .source,
            speakerSide: .sourceSpeaker,
            isFinal: false
        )

        let merged = ConversationLogSession.mergedEntriesMirroringActiveSnapshot(
            current: [trimmedEntry, staleEntry],
            snapshot: [currentEntry],
            retainedEntryIDs: [trimmedEntry.id]
        )

        XCTAssertEqual(merged.map(\.id), [trimmedEntry.id, currentEntry.id])
        XCTAssertFalse(merged.contains { $0.id == staleEntry.id })
    }

    func testLegacyConversationLogDecodeCreatesLaneEntries() throws {
        let json = """
        {
          "id": "00000000-0000-0000-0000-000000000001",
          "startedAt": "1970-01-01T00:01:40Z",
          "updatedAt": "1970-01-01T00:02:00Z",
          "turns": [
            {
              "id": "00000000-0000-0000-0000-000000000002",
              "createdAt": "1970-01-01T00:01:41Z",
              "sourceLanguage": { "id": "ja", "name": "Japanese", "flag": "🇯🇵" },
              "targetLanguage": { "id": "en", "name": "English", "flag": "🇺🇸" },
              "sourceText": "こんにちは",
              "translatedText": "Hello",
              "isPhrase": false,
              "isFinal": true,
              "speakerSide": "sourceSpeaker",
              "visibleOnBothSides": false
            }
          ]
        }
        """

        let session = try JSONDecoder.iso8601.decode(ConversationLogSession.self, from: Data(json.utf8))
        XCTAssertEqual(session.entries.count, 2)
        XCTAssertEqual(session.entries.map(\.laneKind), [.source, .translation])
        XCTAssertEqual(session.entries.map(\.text), ["こんにちは", "Hello"])
    }
}

private extension JSONDecoder {
    static var iso8601: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
