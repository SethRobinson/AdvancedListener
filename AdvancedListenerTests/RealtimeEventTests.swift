import XCTest
@testable import AdvancedListener

@MainActor
final class RealtimeEventTests: XCTestCase {
    func testInterpreterReplacesBothFixedLanguageStreamsAndKeepsOneCaptionSource() {
        for mode in ConversationMode.allCases {
            let sessions = LiveTopology.descriptors(for: mode, sourceLanguageID: "en", targetLanguageID: "ja",
                                                    interpreter: true)
            XCTAssertEqual(sessions.map(\.kind), [.transcription, .interpreter])
            XCTAssertEqual(sessions.filter(LiveSpeechOutput.interpreter.plays).count, 1)
            XCTAssertTrue(sessions.filter(LiveSpeechOutput.language("en").plays).isEmpty)
            let dedicated = LiveTopology.descriptors(for: mode, sourceLanguageID: "en", targetLanguageID: "ja")
            XCTAssertEqual(dedicated.filter(LiveSpeechOutput.language("ja").plays).map(\.targetLanguageID), ["ja"])
            XCTAssertTrue(dedicated.filter(LiveSpeechOutput.silent.plays).isEmpty)
        }
    }

    func testDecodesTranscriptDelta() throws {
        let data = #"{"type":"conversation.item.input_audio_transcription.delta","item_id":"turn-1","delta":"hello"}"#.data(using: .utf8)!
        let event = try JSONDecoder().decode(RealtimeEvent.self, from: data)

        XCTAssertEqual(event.itemID, "turn-1")
        XCTAssertEqual(event.bestText, "hello")
        XCTAssertTrue(event.isTranscriptionText)
        XCTAssertTrue(event.isTranscriptionDelta)
        XCTAssertFalse(event.isTranscriptionCompleted)
        XCTAssertFalse(event.isAudioDelta)
    }

    func testDecodesCompletedTranscriptAsCanonicalFinalText() throws {
        let data = #"{"type":"conversation.item.input_audio_transcription.completed","item_id":"turn-1","transcript":"hello there","audio_start_ms":120,"audio_end_ms":900,"logprobs":[{"token":"hello","logprob":-0.2},{"token":" there","logprob":-0.4}]}"#.data(using: .utf8)!
        let event = try JSONDecoder().decode(RealtimeEvent.self, from: data)

        XCTAssertEqual(event.itemID, "turn-1")
        XCTAssertEqual(event.bestText, "hello there")
        XCTAssertTrue(event.isTranscriptionText)
        XCTAssertFalse(event.isTranscriptionDelta)
        XCTAssertTrue(event.isTranscriptionCompleted)
        XCTAssertEqual(event.audioStartMS, 120)
        XCTAssertEqual(event.audioEndMS, 900)
        XCTAssertEqual(event.averageLogprob ?? 0, -0.3, accuracy: 0.001)
    }

    func testDecodesAudioDeltaAsNonText() throws {
        let data = #"{"type":"response.audio.delta","delta":"AAAA"}"#.data(using: .utf8)!
        let event = try JSONDecoder().decode(RealtimeEvent.self, from: data)

        XCTAssertEqual(event.bestText, "")
        XCTAssertTrue(event.isAudioDelta)
        XCTAssertFalse(event.isTranscriptionText)
    }

    func testDecodesServerErrorMessage() throws {
        let data = #"{"type":"error","error":{"type":"invalid_request_error","code":"invalid_value","message":"bad session"}}"#.data(using: .utf8)!
        let event = try JSONDecoder().decode(RealtimeEvent.self, from: data)

        XCTAssertEqual(event.errorMessage, "bad session")
    }

    func testRecognizesRuntimeRejectionOfServerVAD() throws {
        let data = #"{"type":"error","error":{"type":"invalid_request_error","code":"invalid_value","message":"Turn detection is not supported for this transcription model."}}"#.data(using: .utf8)!
        let event = try JSONDecoder().decode(RealtimeEvent.self, from: data)
        XCTAssertTrue(event.rejectsTurnDetection)
    }

    func testRealtimeTextMergerHandlesIncrementalCumulativeAndFinalText() {
        XCTAssertEqual(
            RealtimeEvent.mergedText(current: "hello", incoming: " there", isFinal: false),
            "hello there"
        )
        XCTAssertEqual(
            RealtimeEvent.mergedText(current: "hello", incoming: "hello there", isFinal: false),
            "hello there"
        )
        XCTAssertEqual(
            RealtimeEvent.mergedText(current: "helloworld", incoming: "hello world", isFinal: true),
            "hello world"
        )
    }

    func testLiveTranscriptionSessionUsesServerVADContextKeywordsAndLogprobs() throws {
        let mode = RealtimeMode.transcription(
            RealtimeTranscriptionConfiguration(
                model: OpenAIModels.liveTranscription,
                languages: ["en", "ja"],
                prompt: "A conversation about Kyoto.",
                keywords: ["Seth", "Rin"],
                manualTurnDetection: false,
                delay: "low",
                includeLogprobs: true,
                noiseReduction: "far_field"
            )
        )

        XCTAssertEqual(mode.url.absoluteString, "wss://api.openai.com/v1/realtime?intent=transcription")
        XCTAssertEqual(mode.appendEventType, "input_audio_buffer.append")
        XCTAssertEqual(mode.modelName, "gpt-live-transcribe")

        let input = try inputAudioConfiguration(from: mode.sessionUpdate)
        let transcription = try XCTUnwrap(input["transcription"] as? [String: Any])
        let format = try XCTUnwrap(input["format"] as? [String: Any])
        let noiseReduction = try XCTUnwrap(input["noise_reduction"] as? [String: Any])

        XCTAssertEqual(transcription["model"] as? String, "gpt-live-transcribe")
        XCTAssertEqual(transcription["languages"] as? [String], ["en", "ja"])
        XCTAssertEqual(transcription["delay"] as? String, "low")
        XCTAssertEqual(transcription["prompt"] as? String, "A conversation about Kyoto.")
        XCTAssertEqual(transcription["keywords"] as? [String], ["Seth", "Rin"])
        let turnDetection = try XCTUnwrap(input["turn_detection"] as? [String: Any])
        XCTAssertEqual(turnDetection["type"] as? String, "server_vad")
        XCTAssertEqual(turnDetection["prefix_padding_ms"] as? Int, 500)
        XCTAssertEqual(turnDetection["silence_duration_ms"] as? Int, 750)
        XCTAssertEqual(format["type"] as? String, "audio/pcm")
        XCTAssertEqual(format["rate"] as? Double, PCMConverter.targetSampleRate)
        XCTAssertEqual(noiseReduction["type"] as? String, "far_field")
        let session = try XCTUnwrap(mode.sessionUpdate["session"] as? [String: Any])
        XCTAssertEqual(session["include"] as? [String], ["item.input_audio_transcription.logprobs"])
    }

    func testCommittedPhraseTranscriptionDisablesTurnDetection() throws {
        let mode = RealtimeMode.transcription(
            RealtimeTranscriptionConfiguration(
                model: OpenAIModels.committedTranscription,
                languages: ["ja"],
                prompt: nil,
                keywords: [],
                manualTurnDetection: true,
                delay: nil,
                includeLogprobs: false,
                noiseReduction: "near_field"
            )
        )

        let input = try inputAudioConfiguration(from: mode.sessionUpdate)
        let transcription = try XCTUnwrap(input["transcription"] as? [String: Any])

        XCTAssertEqual(transcription["model"] as? String, "gpt-transcribe")
        XCTAssertEqual(transcription["languages"] as? [String], ["ja"])
        XCTAssertNil(transcription["delay"])
        XCTAssertTrue(input["turn_detection"] is NSNull)
        XCTAssertTrue(mode.usesManualTurnDetection)
    }

    func testRealtimeDiagnosticsIncludeConfiguredLanguagesAndDelay() {
        let fields = RealtimeMode.transcription(
            RealtimeTranscriptionConfiguration(
                model: OpenAIModels.liveTranscription,
                languages: ["en", "ja"],
                prompt: nil,
                keywords: [],
                manualTurnDetection: false,
                delay: "low",
                includeLogprobs: true,
                noiseReduction: "far_field"
            )
        ).diagnosticFields

        XCTAssertEqual(fields["mode"], "transcription")
        XCTAssertEqual(fields["model"], "gpt-live-transcribe")
        XCTAssertEqual(fields["languages"], "en,ja")
        XCTAssertEqual(fields["manual_turn_detection"], "false")
        XCTAssertEqual(fields["transcription_delay"], "low")
    }

    func testHybridTopologyUsesOneTranscriberAndDirectionSpecificTranslators() {
        let onePerson = LiveTopology.descriptors(
            for: .standard,
            sourceLanguageID: "en",
            targetLanguageID: "ja"
        )
        XCTAssertEqual(onePerson.filter { $0.kind == .transcription }.count, 1)
        XCTAssertEqual(onePerson.filter { $0.kind == .translation }.count, 2)
        XCTAssertEqual(
            Set(onePerson.filter { $0.kind == .translation }.map(\.targetLanguageID)),
            Set(["en", "ja"])
        )

        let twoPeople = LiveTopology.descriptors(
            for: .twoPerson,
            sourceLanguageID: "en",
            targetLanguageID: "ja"
        )
        XCTAssertEqual(twoPeople.filter { $0.kind == .transcription }.count, 1)
        XCTAssertEqual(twoPeople.filter { $0.kind == .translation }.count, 2)
        XCTAssertEqual(
            Set(twoPeople.filter { $0.kind == .translation }.map(\.targetLanguageID)),
            Set(["en", "ja"])
        )

        let unsupported = LiveTopology.descriptors(
            for: .standard,
            sourceLanguageID: "en",
            targetLanguageID: "nl"
        )
        XCTAssertEqual(unsupported.filter { $0.kind == .transcription }.count, 1)
        XCTAssertEqual(unsupported.filter { $0.kind == .translation }.count, 1)
        XCTAssertEqual(unsupported.first(where: { $0.kind == .translation })?.targetLanguageID, "en")
    }

    func testRealtimeTranslationUsesDedicatedEndpointAndEventContract() throws {
        let mode = RealtimeMode.translation(model: OpenAIModels.liveTranslation, targetLanguageID: "ja")
        XCTAssertEqual(
            mode.url.absoluteString,
            "wss://api.openai.com/v1/realtime/translations?model=gpt-realtime-translate"
        )
        XCTAssertEqual(mode.appendEventType, "session.input_audio_buffer.append")
        let session = try XCTUnwrap(mode.sessionUpdate["session"] as? [String: Any])
        let audio = try XCTUnwrap(session["audio"] as? [String: Any])
        let output = try XCTUnwrap(audio["output"] as? [String: Any])
        XCTAssertEqual(output["language"] as? String, "ja")

        let eventData = #"{"type":"session.output_transcript.delta","delta":"こんにちは","elapsed_ms":800}"#.data(using: .utf8)!
        let event = try JSONDecoder().decode(RealtimeEvent.self, from: eventData)
        XCTAssertTrue(event.isTranslationTranscriptDelta)
        XCTAssertEqual(event.elapsedMS, 800)

        let inputEventData = #"{"type":"session.input_transcript.delta","delta":"hello","elapsed_ms":800}"#.data(using: .utf8)!
        let inputEvent = try JSONDecoder().decode(RealtimeEvent.self, from: inputEventData)
        XCTAssertTrue(inputEvent.isTranslationInputTranscriptDelta)
    }

    func testModeChangeRecyclesTheSingleTranscriptionSession() {
        let current = Set(LiveTopology.descriptors(
            for: .standard,
            sourceLanguageID: "en",
            targetLanguageID: "ja"
        ))
        let desired = LiveTopology.descriptors(
            for: .twoPerson,
            sourceLanguageID: "en",
            targetLanguageID: "ja"
        )
        let recycles = LiveTopology.recyclesExistingSessions(for: "conversation_mode_changed")

        XCTAssertTrue(recycles)
        XCTAssertEqual(
            Set(LiveTopology.descriptorsToClose(current: current, desired: desired, recyclesExisting: recycles)),
            current
        )
        XCTAssertEqual(
            LiveTopology.descriptorsToOpen(current: current, desired: desired, recyclesExisting: recycles),
            desired
        )
    }

    func testLanguageChangeReplacesTheTranscriptionDescriptor() {
        let current = Set(LiveTopology.descriptors(
            for: .standard,
            sourceLanguageID: "en",
            targetLanguageID: "ja"
        ))
        let desired = LiveTopology.descriptors(
            for: .standard,
            sourceLanguageID: "es",
            targetLanguageID: "en"
        )

        XCTAssertEqual(
            Set(LiveTopology.descriptorsToClose(current: current, desired: desired)),
            current
        )
        XCTAssertEqual(
            LiveTopology.descriptorsToOpen(current: current, desired: desired),
            desired
        )
    }

    func testStructuredTranslationResultDecodesMixedSegments() throws {
        let data = #"""
        {
          "route": "mixed",
          "segments": [
            {
              "source_text": "Hello",
              "source_language": "en",
              "target_language": "ja",
              "translated_text": "こんにちは"
            },
            {
              "source_text": "世界",
              "source_language": "ja",
              "target_language": "en",
              "translated_text": "world"
            }
          ]
        }
        """#.data(using: .utf8)!

        let result = try JSONDecoder().decode(OpenAITranslationResult.self, from: data)

        XCTAssertEqual(result.route, .mixed)
        XCTAssertEqual(result.segments.count, 2)
        XCTAssertEqual(result.segments[0].translatedText, "こんにちは")
        XCTAssertEqual(result.segments[1].targetLanguage, "en")
    }

    func testResponsesTranslationUsesFixedModelAndStrictStructuredOutput() async throws {
        TranslationURLProtocolStub.lastRequest = nil
        TranslationURLProtocolStub.lastBody = nil
        TranslationURLProtocolStub.structuredResult = TranslationURLProtocolStub.translationResult
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [TranslationURLProtocolStub.self]
        let service = OpenAIHTTPService(session: URLSession(configuration: configuration))

        let result = try await service.translate(
            text: "Hello.",
            sourceLanguage: LanguageOption.option(for: "en"),
            targetLanguage: LanguageOption.option(for: "ja"),
            recentContext: ["ja: おはよう。"],
            isTwoPerson: true,
            apiKey: "test-key"
        )

        XCTAssertEqual(result.route, .source)
        XCTAssertEqual(result.segments.map(\.translatedText), ["こんにちは。"])

        let request = try XCTUnwrap(TranslationURLProtocolStub.lastRequest)
        XCTAssertEqual(request.url?.absoluteString, "https://api.openai.com/v1/responses")
        XCTAssertEqual(request.httpMethod, "POST")
        let bodyData = try XCTUnwrap(TranslationURLProtocolStub.lastBody)
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: bodyData) as? [String: Any])
        let reasoning = try XCTUnwrap(body["reasoning"] as? [String: Any])
        let text = try XCTUnwrap(body["text"] as? [String: Any])
        let format = try XCTUnwrap(text["format"] as? [String: Any])

        XCTAssertEqual(body["model"] as? String, "gpt-6.2-sol")
        XCTAssertEqual(body["store"] as? Bool, false)
        XCTAssertEqual(reasoning["effort"] as? String, "low")
        XCTAssertEqual(reasoning["context"] as? String, "current_turn")
        XCTAssertEqual(format["type"] as? String, "json_schema")
        XCTAssertEqual(format["strict"] as? Bool, true)
        XCTAssertNotNil(format["schema"] as? [String: Any])
    }

    func testSolReconciliationUsesBoundedStructuredCanonicalTurns() async throws {
        TranslationURLProtocolStub.lastRequest = nil
        TranslationURLProtocolStub.lastBody = nil
        TranslationURLProtocolStub.structuredResult = [
            "turns": [[
                "observation_ids": ["obs-1"],
                "segment_index": 0,
                "speaker_side": "sourceSpeaker",
                "source_language": "en",
                "source_text": "Hello.",
                "target_language": "ja",
                "translated_text": "こんにちは。",
                "uncertain": false
            ]]
        ]
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [TranslationURLProtocolStub.self]
        let service = OpenAIHTTPService(session: URLSession(configuration: configuration))
        let observation = TranscriptionObservation(
            id: "obs-1",
            createdAt: Date(),
            startAudioMS: 100,
            endAudioMS: 900,
            transcript: "Hello.",
            recoveredTranscript: nil,
            averageLogprob: -0.1,
            translationCandidates: [
                RealtimeTranslationCandidate(
                    targetLanguageID: "ja",
                    text: "こんにちは。",
                    startAudioMS: 100,
                    endAudioMS: 900
                )
            ],
            inputTranscriptCandidates: [
                RealtimeInputTranscriptCandidate(
                    translatorTargetLanguageID: "ja",
                    text: "Hello.",
                    startAudioMS: 100,
                    endAudioMS: 900
                )
            ]
        )

        let result = try await service.reconcile(
            frozenTurns: [],
            mutableTurns: [],
            observations: [observation],
            sourceLanguage: LanguageOption.option(for: "en"),
            targetLanguage: LanguageOption.option(for: "ja"),
            isTwoPerson: true,
            conversationContext: "A greeting.",
            glossary: ["Seth"],
            apiKey: "test-key"
        )
        XCTAssertEqual(result.turns.first?.translatedText, "こんにちは。")

        let bodyData = try XCTUnwrap(TranslationURLProtocolStub.lastBody)
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: bodyData) as? [String: Any])
        XCTAssertEqual(body["model"] as? String, "gpt-6.2-sol")
        XCTAssertEqual(body["service_tier"] as? String, "priority")
        XCTAssertEqual(body["store"] as? Bool, false)
        let reasoning = try XCTUnwrap(body["reasoning"] as? [String: Any])
        XCTAssertEqual(reasoning["effort"] as? String, "low")
        let text = try XCTUnwrap(body["text"] as? [String: Any])
        let format = try XCTUnwrap(text["format"] as? [String: Any])
        XCTAssertEqual(format["name"] as? String, "listener_canonical_turns")
        XCTAssertEqual(format["strict"] as? Bool, true)
    }

    private func captionObservation(_ id: String, _ text: String, recovered: String? = nil) -> TranscriptionObservation {
        TranscriptionObservation(id: id, createdAt: Date(), startAudioMS: 0, endAudioMS: 7_000,
            transcript: text, recoveredTranscript: recovered, averageLogprob: -0.2,
            translationCandidates: [], inputTranscriptCandidates: [])
    }

    func testManualTurnRecoveryRetainsOpeningJapanesePhraseBeyondFourSeconds() throws {
        var timeline = ManualTranscriptionTimeline()
        // A 7-second response after a previous commit at 8 seconds. Its opening
        // phrase is at 10 seconds; the old last-4.5s recovery window lost it.
        timeline.enqueue(totalBytes: 18_000 * 48, pendingBytes: 10_000 * 48, speechStartMS: 10_000)
        timeline.enqueue(totalBytes: 26_000 * 48, pendingBytes: 8_000 * 48, speechStartMS: 20_000)
        let first = try XCTUnwrap(timeline.acknowledge())
        XCTAssertEqual(first, 9_500..<18_000)
        var pcm = Data(repeating: 0, count: 19_000 * 48)
        pcm.replaceSubrange(10_000 * 48..<10_100 * 48, with: Data(repeating: 7, count: 100 * 48))
        pcm.removeFirst(4_000 * 48) // rolling buffer with nonzero Data.startIndex
        let recovered = try XCTUnwrap(RollingAudioBuffer.recoveryAudio(
            pcm, totalBytes: 19_000 * 48, startAudioMS: first.lowerBound, endAudioMS: first.upperBound))
        XCTAssertEqual(recovered.count, 9_500 * 48)
        XCTAssertTrue(recovered.contains(7), "Recovery must include the opening phrase")
        XCTAssertEqual(timeline.acknowledge(), 19_500..<26_000)
        XCTAssertNil(timeline.acknowledge())
        timeline.enqueue(totalBytes: 30_000 * 48, pendingBytes: 4_000 * 48, speechStartMS: nil)
        timeline.reset()
        XCTAssertNil(timeline.acknowledge(), "A reconnect must not bind an old range to a new item")
    }

    func testNewObservationDoesNotReopenOlderFrozenTurn() {
        let observations = (1...4).map { captionObservation("obs-\($0)", "Hello there.") }
        let turns = (1...3).map { index in
            CanonicalTurn(id: "turn-\(index)", observationIDs: ["obs-\(index)"], segmentIndex: 0,
                createdAt: Date(), startAudioMS: nil, endAudioMS: nil, speakerSide: .sourceSpeaker,
                sourceLanguageID: "en", sourceText: "Hello there.", targetLanguageID: "ja",
                translatedText: "こんにちは。", state: .final)
        }
        XCTAssertEqual(LiveCaptionEvidence.mutableObservationIDs(observations: observations, turns: turns),
                       Set(["obs-3", "obs-4"]))
    }

    func testReconciliationCorrectsSourceTranslationSwapFromASREvidence() async throws {
        TranslationURLProtocolStub.structuredResult = ["turns": [[
            "observation_ids": ["japanese"], "segment_index": 0, "speaker_side": "targetSpeaker",
            "source_language": "en", "source_text": "The train sounds good. Parking is expensive.",
            "target_language": "ja", "translated_text": "電車がいいですね。駐車場も高いです。", "uncertain": false
        ]]]
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [TranslationURLProtocolStub.self]
        let service = OpenAIHTTPService(session: URLSession(configuration: configuration))
        let observation = captionObservation("japanese", "駐車場も高いです。",
            recovered: "電車がいいですね。駐車場も高いです。")
        let result = try await service.reconcile(frozenTurns: [], mutableTurns: [], observations: [observation],
            sourceLanguage: .option(for: "ja"), targetLanguage: .option(for: "en"), isTwoPerson: false,
            conversationContext: "", glossary: [], apiKey: "test-key")
        let turn = try XCTUnwrap(result.turns.first)
        XCTAssertEqual(turn.sourceLanguageID, "ja")
        XCTAssertTrue(turn.sourceText.hasPrefix("電車がいいですね。"))
        XCTAssertEqual(turn.targetLanguageID, "en")
        XCTAssertEqual(turn.speakerSide, .sourceSpeaker)
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: TranslationURLProtocolStub.lastBody!) as? [String: Any])
        let input = try XCTUnwrap(body["input"] as? [[String: Any]])
        let evidenceJSON = try XCTUnwrap((input[1]["content"] as? String)?.data(using: .utf8))
        let evidence = try XCTUnwrap(JSONSerialization.jsonObject(with: evidenceJSON) as? [String: Any])
        let sent = try XCTUnwrap(evidence["mutable_observations"] as? [[String: Any]])
        XCTAssertEqual(sent[0]["spoken_language_from_asr"] as? String, "ja")
    }

    func testMixedOrConflictingASRDoesNotForceOneLanguage() {
        let languages = [LanguageOption.option(for: "en"), .option(for: "ja")]
        XCTAssertNil(LiveCaptionEvidence.sourceLanguage(for: [captionObservation("mixed", "Hello, how are you? 元気ですか？")], languages: languages))
        XCTAssertNil(LiveCaptionEvidence.sourceLanguage(for: [captionObservation("conflict", "The train sounds good.", recovered: "電車がいいですね。")], languages: languages))
    }

    func testCloudSpeechUsesCurrentRealtimeModelAndReadsSuppliedText() throws {
        let config = RealtimeSpeechConfiguration(text: "Where is the station?", voice: "coral", speed: 3)
        XCTAssertEqual(config.url.path, "/v1/realtime")
        XCTAssertTrue(config.url.absoluteString.contains("gpt-realtime-2.1-mini"))
        let session = try XCTUnwrap(config.sessionUpdate["session"] as? [String: Any])
        let audio = try XCTUnwrap(session["audio"] as? [String: Any])
        let output = try XCTUnwrap(audio["output"] as? [String: Any])
        XCTAssertEqual(output["speed"] as? Double, 1.5)
        XCTAssertEqual((output["format"] as? [String: Any])?["rate"] as? Int, 24000)
        let response = try XCTUnwrap(config.responseCreate["response"] as? [String: Any])
        XCTAssertEqual(response["conversation"] as? String, "none")
        let input = try XCTUnwrap(response["input"] as? [[String: Any]])
        let content = try XCTUnwrap(input[0]["content"] as? [[String: String]])
        XCTAssertEqual(content[0]["text"], "Where is the station?")
        XCTAssertTrue((response["instructions"] as? String)?.contains("Do not answer") == true)
    }

    func testStudyModelMigrationPreservesCustomChoice() {
        let name = "StudyModelMigration.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set("gpt-5.6-sol", forKey: "studyModel")
        XCTAssertEqual(AppSettings(defaults: defaults).studyModel, "gpt-6.2-sol")
        defaults.set("gpt-6.2-astra", forKey: "studyModel")
        XCTAssertEqual(AppSettings(defaults: defaults).studyModel, "gpt-6.2-astra")
    }

    func testModelSelectionIsFixedForTheNewPipeline() {
        XCTAssertEqual(OpenAIModels.liveTranscription, "gpt-live-transcribe")
        XCTAssertEqual(OpenAIModels.liveTranslation, "gpt-realtime-translate")
        XCTAssertEqual(OpenAIModels.committedTranscription, "gpt-transcribe")
        XCTAssertEqual(OpenAIModels.translation, "gpt-6.2-sol")
        XCTAssertEqual(OpenAIModels.study, "gpt-6.2-sol")
    }

    func testAppSettingsDefaultsStudyToCurrentSol() {
        let suiteName = "RealtimeEventTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = AppSettings(defaults: defaults)

        XCTAssertEqual(settings.studyModel, OpenAIModels.study)
    }

    func testRollingAudioBufferSlicesRelativeToTrimmedDataStartIndex() throws {
        var buffer = Data((0..<100).map(UInt8.init))
        buffer.removeFirst(25)

        let slice = try XCTUnwrap(
            RollingAudioBuffer.subdata(buffer, relativeRange: 10..<20)
        )

        XCTAssertEqual(slice, Data((35..<45).map(UInt8.init)))
        XCTAssertNil(RollingAudioBuffer.subdata(buffer, relativeRange: -1..<10))
        XCTAssertNil(RollingAudioBuffer.subdata(buffer, relativeRange: 70..<80))
    }

    func testManualTranscriptionCommitGateRejectsShortAndOverlappingCommits() {
        XCTAssertFalse(
            ManualTranscriptionCommitGate.canBegin(
                pendingBytes: 4_799,
                minimumBytes: 4_800,
                isCommitting: false
            )
        )
        XCTAssertFalse(
            ManualTranscriptionCommitGate.canBegin(
                pendingBytes: 9_600,
                minimumBytes: 4_800,
                isCommitting: true
            )
        )
        XCTAssertTrue(
            ManualTranscriptionCommitGate.canBegin(
                pendingBytes: 4_800,
                minimumBytes: 4_800,
                isCommitting: false
            )
        )
    }

    func testLanguageIdentityFilterRoutesEnglishAndJapaneseScripts() {
        let filter = LanguageIdentityFilter()

        let englishForJapanese = filter.verdict(
            for: "Hello, I'm speaking English.",
            expectedLanguage: LanguageOption.option(for: "ja")
        )
        XCTAssertTrue(englishForJapanese.isRejected)
        XCTAssertEqual(englishForJapanese.detectedLanguageID, "en")

        let japaneseForEnglish = filter.verdict(
            for: "こんにちは、元気ですか。",
            expectedLanguage: LanguageOption.option(for: "en")
        )
        XCTAssertTrue(japaneseForEnglish.isRejected)
        XCTAssertEqual(japaneseForEnglish.detectedLanguageID, "ja")
    }

    func testHeldPhraseVisibilityStillMatchesConversationMode() {
        let entry = TranscriptEntry(
            language: LanguageOption.option(for: "ja"),
            text: "こんにちは。",
            laneKind: .translation,
            speakerSide: .targetSpeaker,
            isPhrase: true,
            visibleOnBothSides: true
        )

        XCTAssertTrue(entry.isVisible(on: .sourceSpeaker, in: .standard))
        XCTAssertTrue(entry.isVisible(on: .sourceSpeaker, in: .twoPerson))
        XCTAssertTrue(entry.isVisible(on: .targetSpeaker, in: .twoPerson))
    }

    func testTranscriptEntryPersistsTranslationPlaceholderStateAndDecodesLegacyEntries() throws {
        let placeholder = TranscriptEntry(
            language: LanguageOption.option(for: "ja"),
            laneKind: .translation,
            isTranslating: true
        )
        let encoded = try JSONEncoder().encode(placeholder)
        let decoded = try JSONDecoder().decode(TranscriptEntry.self, from: encoded)
        XCTAssertTrue(decoded.isTranslating)
        XCTAssertTrue(decoded.hasVisibleContent)

        var legacyObject = try XCTUnwrap(
            JSONSerialization.jsonObject(with: encoded) as? [String: Any]
        )
        legacyObject.removeValue(forKey: "isTranslating")
        let legacyData = try JSONSerialization.data(withJSONObject: legacyObject)
        let legacyEntry = try JSONDecoder().decode(TranscriptEntry.self, from: legacyData)
        XCTAssertFalse(legacyEntry.isTranslating)
        XCTAssertFalse(legacyEntry.hasVisibleContent)
    }

    private func inputAudioConfiguration(from update: [String: Any]) throws -> [String: Any] {
        XCTAssertEqual(update["type"] as? String, "session.update")
        let session = try XCTUnwrap(update["session"] as? [String: Any])
        XCTAssertEqual(session["type"] as? String, "transcription")
        let audio = try XCTUnwrap(session["audio"] as? [String: Any])
        return try XCTUnwrap(audio["input"] as? [String: Any])
    }
}

private final class TranslationURLProtocolStub: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var lastRequest: URLRequest?
    nonisolated(unsafe) static var lastBody: Data?
    nonisolated(unsafe) static var structuredResult: [String: Any] = translationResult
    nonisolated(unsafe) static let translationResult: [String: Any] = [
        "route": "source",
        "segments": [[
            "source_text": "Hello.",
            "source_language": "en",
            "target_language": "ja",
            "translated_text": "こんにちは。"
        ]]
    ]

    override class func canInit(with request: URLRequest) -> Bool { true }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.lastRequest = request
        Self.lastBody = request.httpBody ?? Self.readData(from: request.httpBodyStream)
        let outputTextData = try! JSONSerialization.data(withJSONObject: Self.structuredResult)
        let outputText = String(data: outputTextData, encoding: .utf8)!
        let responseBody = try! JSONSerialization.data(withJSONObject: [
            "status": "completed",
            "output": [[
                "content": [[
                    "type": "output_text",
                    "text": outputText
                ]]
            ]]
        ])
        let response = HTTPURLResponse(
            url: request.url!,
            statusCode: 200,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"]
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: responseBody)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}

    private static func readData(from stream: InputStream?) -> Data? {
        guard let stream else { return nil }
        stream.open()
        defer { stream.close() }
        var result = Data()
        var buffer = [UInt8](repeating: 0, count: 4_096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            guard count >= 0 else { return nil }
            if count == 0 { break }
            result.append(buffer, count: count)
        }
        return result
    }
}
