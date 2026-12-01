# Advanced Listener Agent Notes

Advanced Listener is a SwiftUI app by Seth A. Robinson for iPhone, iPad, Mac Catalyst, and native macOS. It is a personal BYOK OpenAI language-listening tool: the API key is stored in Keychain, audio is captured or replayed from a file, and the UI shows live transcription, live translation, hold-to-speak phrase translation, transcript-bubble speech, and study responses.

If project structure, model choices, scripts, signing details, or automation hooks change, update this file in the same change. Re-open it when returning to the project after major edits so future work starts from current assumptions.

## Project Shape

- Public-facing setup and feature documentation lives in `README.md`, with data handling in `docs/PRIVACY.md` and publication notes in `docs/PUBLISHING.md`. The repository uses the MIT license.
- `AdvancedListenerApp.swift` presents a tappable 1.8-second launch splash with the app name and shared `AppVersion.display` used by About. It respects Reduce Motion and does not block app initialization.
- Study text uses inline Markdown with whitespace preserved so paragraphs and examples remain separated in SwiftUI `Text`.
- `python3 Scripts/check-publication.py` runs redacted Gitleaks checks over all reachable Git history and tracked/non-ignored working files. Reports stay in ignored `build/`; never publish raw logs or credentials.
- `python3 Scripts/prepare-publication.py` prepares a fresh source snapshot and checksum manifest under ignored `build/publication-review/`, with no Git history and the public copy's development team cleared. It never commits or pushes. The original history contains private device details and older photo metadata; use the reviewed fresh snapshot for the first public commit.
- `python3 Scripts/capture-readme-media.py` builds an isolated temporary copy with `docs/preview/DocumentationPreview.swift`, then captures actual UI with authored sample text on a disposable simulator. It never starts listening or loads a key. These fixtures are not part of the app target; keep the README's sample-content labels when refreshing media.

- Xcode project: `AdvancedListener.xcodeproj`
- Main app target: `AdvancedListener`
- Unit test target: `AdvancedListenerTests`
- Bundle id currently used for signing/running: `com.rtsoft.AdvancedListener`
- Signing: select your own development team for device installs. No signing credentials are included.
- Deployment target: iOS 17+
- Main app state lives in `AdvancedListener/ListenerViewModel.swift`.
- `AdvancedListener/Resources/SmokeAudio` is copied into app bundles by a Debug-only build script for automation; Release builds delete/omit `SmokeAudio` so pregenerated smoke-test dialog is not shipped. Keep `AdvancedListener/Resources/SmokeAudio.xcfilelist` and `AdvancedListener/Resources/SmokeAudio-output.xcfilelist` in sync when smoke audio files change; `Scripts/make-varied-dialog-audio.sh` refreshes both after regenerating the dialog corpus.
- About screen UI lives in `AdvancedListener/Views/AboutView.swift` and opens from the options menu.
- User settings live in `AdvancedListener/AppSettings.swift`; fixed OpenAI model selections live in `OpenAIModels` in `AdvancedListener/Models.swift`.
- Shared models, launch configuration, and prompt interpolation live in `AdvancedListener/Models.swift`.
- OpenAI transcription and dedicated translation realtime WebSocket code lives in `AdvancedListener/Services/OpenAIRealtimeClient.swift`.
- OpenAI Sol reconciliation, bounded recovery transcription, study, and HTTP TTS code lives in `AdvancedListener/Services/OpenAIHTTPService.swift`. Cloud TTS uses chunked 24 kHz PCM streaming rather than waiting for the complete response.
- Apple speech voice selection and on-device `AVSpeechSynthesizer` playback live in `AdvancedListener/Services/SystemSpeechSynthesizer.swift`. Create a fresh synthesizer for every utterance: reusing one across the live microphone's `playAndRecord` -> `playback` -> `playAndRecord` audio-session cycles causes later utterances to become truncated or garbled on physical iOS devices.
- Mic/file audio capture and 24 kHz mono PCM16 conversion live in `AdvancedListener/Services/AudioCaptureEngine.swift` and `AdvancedListener/Services/PCMConverter.swift`. iOS live capture defaults to `playAndRecord`/`voiceChat`, requests voice processing with AGC, preserves external headset routes and otherwise prefers the built-in mic when available, and sets input gain to maximum when the active route exposes gain control. While live microphone listening is active, `ListenerViewModel` monitors audio chunk liveness and restarts capture if the engine is running but stops delivering buffers. Launch automation can set `ADVANCED_LISTENER_AUDIO_CAPTURE_PROFILE=measurement` for self-speaker smoke tests where iOS echo cancellation would otherwise suppress the test audio.
- Local text-only conversation log persistence lives in `AdvancedListener/Services/ConversationLogStore.swift` and stores one JSON file per conversation session under Application Support.
- API keys must stay out of git; use Keychain or launch environment injection only.

## OpenAI Behavior

- All live listening modes keep exactly one authoritative `gpt-live-transcribe` session, receiving continuous 24 kHz PCM16 including silence, both configured language IDs, far-field noise reduction, context/keywords and logprobs. Current OpenAI documentation requires `turn_detection=null` for this model, so begin with manual commits rather than probing unsupported server VAD. Commit only after audio-level silence and translator-idle evidence agree, with a 950 ms maximum translator hold. Ignore sub-200 ms detections and isolated spikes; serialize commits and never send less than 100 ms. Clear idle-only buffers, including on file completion. `ManualTranscriptionTimeline` binds each local PCM range to the acknowledged server item ID before recovery; never substitute arrival time or a last-four-seconds slice for a known turn. Recover manually bounded observations once with `gpt-transcribe` and both language hints. The old capability-error handler remains defensive compatibility code.
- `LiveCaptionEvidence` keeps only the newest two observations editable, expanding only for an already merged turn. Older unrelated captions stay frozen. Original/recovered ASR establishes spoken language; translated candidates cannot establish which language was spoken. Clear, consistent monolingual ASR can correct a reversed source/translation pair; mixed or conflicting evidence is not forced to one language. Recovery completion logs include text only when explicit smoke text logging is enabled.
- Supported output directions also open `gpt-realtime-translate` sidecars at `/v1/realtime/translations`, one per supported configured output language in both 1 Person and 2 People modes when silent or using listen-along. Each sidecar receives exact 200 ms / 9,600-byte PCM frames. Its transcript deltas stay hidden and serve only as independent evidence for Sol; after a source line finalizes, the Translation pane immediately creates an animated `Translating` placeholder bubble and replaces that same bubble only when canonical reconciliation completes. Placeholder entries intentionally have empty text and must remain visible via `TranscriptEntry.hasVisibleContent`. In 1 Person mode both configured languages are peers: either may be spoken, both remain on `sourceSpeaker`, and each is translated into the other without mismatch warnings. Any input transcript deltas emitted by the deployment provide additional ASR evidence, and silent mode discards translated audio. Unsupported output directions remain on the Sol-only path. A failed sidecar reconnects independently while transcription and Sol translation continue.
- The speaker menu next to the view selector defaults to Silent. “Hear <language>” plays only that configured target’s translation stream. “Two-way interpreter” is experimental: select it before or during Listen to replace the fixed-target translation streams with one bilingual `gpt-live-1.1` session at `/v1/live/sessions`. Its `session.start`/ `session.started` handshake precedes audio appends. Changing spoken modes immediately clears queued playback. Entering or leaving the interpreter while listening automatically reconfigures the output sessions and preserves the microphone, authoritative transcript, and conversation. It takes Conversation Context and Names / Terms as interpretation hints, interprets questions and commands, and can be muted while listening. The authoritative transcriber and Sol still produce corrected captions, logs and study context in all modes. Spoken wording can differ from the corrected caption.
- Live spoken output uses a 24 kHz player node on the microphone capture engine with iOS voice processing. Connect the node to the mixer **before** starting capture; attaching it for the first time from the output delta handler can crash a physical iPad. Capture continues while interpretation plays. Reserve at least 320 ms of PCM before playback (800 ms for the translator’s 400 ms packets), refill during silence and increase the reserve after a speech underrun. Log `live.speech.underrun` and count `live.speech.played` only after an audible buffer finishes. Bound the queue and flush old audio when muting, changing output, reconnecting or stopping. The separate bubble/hold speech interruption rules below still apply.
- Final live state is a canonical turn ledger. The newest two observations remain editable; older turns freeze. After 350 ms of evidence collection, one serialized `gpt-6.2-sol` Responses request with low reasoning, priority processing, `store=false`, eight frozen turns, two mutable turns, raw observations, logprobs, recovery transcripts, and realtime translation candidates transactionally splits/merges, routes, repairs, and translates the mutable turns. Priority processing is limited to this latency-critical live path; study, hold fallback, and offline judges retain their existing/default service tier. Evidence arriving during a request is coalesced into at most one follow-up revision unless a new finalized observation or recovery transcript creates a new trigger; stale responses cannot overwrite newer state.
- Up to 15 seconds of PCM stays memory-only. The rolling `Data` buffer may have a nonzero `startIndex` after trimming, so recovery slicing must convert relative byte offsets through `recoveryAudioBuffer.startIndex` before calling `subdata(in:)`. Low confidence, implausibly short text, maximum-duration boundaries, mixed/ambiguous routing, or Sol uncertainty may trigger one bounded `gpt-transcribe` recovery request with the same languages, context, keywords, and recent canonical source turns.
- Live realtime sessions auto-reconnect on recoverable stream endings or transient send/receive failures; bad API keys, invalid requests, local audio failures, and similar serious errors leave the app failed and surface the in-app log. On stop, translation sidecars receive `session.close` and drain trailing output before disconnection.
- Hold-to-speak reuses the same audio input path and a short-lived manual-turn `gpt-transcribe` session. Supported output languages also use a short-lived realtime translator; translated audio is buffered and played only after release, after `session.close` has been acknowledged with `session.closed`. Unsupported directions or translator failure use Sol text translation plus the configured speech output.
- Hold-to-speak controls are visible only while live listening is inactive; hide the standard-mode footer and both 2 Person side rails whenever the global connection state is connecting, listening, or reconnecting.
- In 2 People mode, hold-to-speak phrase results are visible on both conversation panes; live listening turns remain side-specific.
- Every transcript and translation bubble uses the same long-press action strip for Speak, Copy, and Study in both conversation modes; do not add permanent per-bubble action icons, native selection menus, or a separate upper-pane menu. Copy briefly shows an opaque in-bubble confirmation, and Speak shows generating/playing activity on the selected bubble while speech is prepared and played.
- Bubble Speak defaults to the best installed Apple voice matching its language. Optional cloud speech now uses `gpt-realtime-2.1-mini` over `/v1/realtime`, waits for session configuration acknowledgement, and reads supplied text without answering it. Output is 24 kHz PCM, delivered to `PCMPlayer` in chunks of at most 100 ms; speed is 0.25–1.5x for cloud speech. Streams close on completion, error, cancellation or a 90-second deadline. The buffered speech-dump helper collects this same stream; it no longer uses the retiring `/v1/audio/speech` endpoint. Default `gpt-5.6-sol` Study settings migrate to `gpt-6.2-sol`, while custom choices remain intact.
- Spoken playback temporarily stops/mutes live microphone capture, uses a playback audio session, and automatically restarts capture afterward while leaving realtime network sessions connected; the liveness watchdog must not restart capture during this intentional pause.
- Study uses `gpt-6.2-sol` by default with the configurable prompt template plus selected text, source language, target language, and nearby transcript context.
- Conversation logging is local and on by default and live entries are persisted from canonical turns, not raw observations. The main options menu exposes `View Logs`; settings expose `System Logs`, which shows the most recent 200 diagnostic log lines from the in-memory logger.
- Live listening stops when the app becomes inactive/backgrounded unless the user enables Background Mode in settings. iOS background listening relies on the `audio` `UIBackgroundModes` Info.plist entry plus the app's `playAndRecord` audio session.

## Automation Hooks

Debug simulator builds also accept `ADVANCED_LISTENER_DEMO_LARGE_CAPTIONS=1` to select 24-point captions for recording. The hook changes presentation only, never transcript data, and is absent from Release/device builds. `Scripts/check-listening-demo.py` validates the staged capture before rendering, joining only adjacent same-language bubbles when pauses split a scripted utterance.

Physical-device smoke scripts require `DEVICE_ID` from the process environment. Find it with `xcrun devicectl list devices`; do not commit personal device names or identifiers.

`LaunchConfiguration.current()` reads these environment variables or launch arguments:

- `ADVANCED_LISTENER_API_KEY`
- `ADVANCED_LISTENER_AUDIO_FILE`
- `ADVANCED_LISTENER_LIVE_SPEECH` (output language ID or `interpreter`; ephemeral)
- `ADVANCED_LISTENER_DUPLEX_TEST_AUDIO` (Debug only; WAV in app Documents mixed into the real microphone stream to test physical playback and acoustic echo)
- `ADVANCED_LISTENER_AUDIO_CAPTURE_PROFILE`
- `ADVANCED_LISTENER_REPLAY_AUDIO`
- `ADVANCED_LISTENER_AUTO_START`
- `ADVANCED_LISTENER_DIAGNOSTIC_LOG`
- `ADVANCED_LISTENER_SMOKE_LOG`
- `ADVANCED_LISTENER_SMOKE_LOG_TEXT`
- `ADVANCED_LISTENER_SPOKEN_AUDIO_DUMP_DIR`
- `ADVANCED_LISTENER_SPEECH_DUMP_TEXT`
- `ADVANCED_LISTENER_SPEECH_TEST_TEXT`
- `ADVANCED_LISTENER_SPEECH_TEST_REPEAT_COUNT` (automation-only, clamped to 1...5; repeats selected-text speech in one listening session to catch audio-session reuse regressions)
- `ADVANCED_LISTENER_SPEECH_OUTPUT_MODE`
- `ADVANCED_LISTENER_SPEAKER_TEST_AUDIO`
- `ADVANCED_LISTENER_SPEAKER_TEST_AUDIO_SEQUENCE`
- `ADVANCED_LISTENER_HOLD_TEST_AUDIO`
- `ADVANCED_LISTENER_HOLD_TEST_DIRECTIONS`
- `ADVANCED_LISTENER_SOURCE_LANGUAGE`
- `ADVANCED_LISTENER_TARGET_LANGUAGE`
- `ADVANCED_LISTENER_CONVERSATION_MODE`
- `ADVANCED_LISTENER_CONVERSATION_CONTEXT`
- `ADVANCED_LISTENER_NAMES_TERMS`
- `ADVANCED_LISTENER_KEYCHAIN_SERVICE`

For simulator launches through `simctl`, prefix environment variables with `SIMCTL_CHILD_`.

Useful scripts:

- `python3 Scripts/make-demo-voices.py --scene retro|french` generates two staged demos with `gpt-realtime-2.1`: a short EN/JA retro-gear argument (cedar/marin) and a FR/EN radio-repair conversation (coral/ash). Requires websockets 15+, environment key or explicit `--keychain-service`; checks generated transcripts against the script. Raw WAVs and manifests stay under ignored `build/demo-voices/<scene>/`. `--turns` regenerates selected 1-based turns within that scene.
- `python3 Scripts/capture-listening-demo.py --scene retro|french --large-captions` records real paid-API sessions on disposable iPad simulators: retro uses 1 Person / Silent, French uses 2 People / Silent. Uses the Debug build at `build/DemoCapture/`; `--app` can override it. Reads an environment API key or explicit `--keychain-service`; never prints it. Timing, raw footage, script references and logs stay in `build/listening-demo/<scene>/`. Each capture terminates its app and deletes its simulator in `finally`, including failure and interrupt. `check-listening-demo.py` accepts a scene log and verifies its script plus speaker lanes in 2 People mode.
- `python3 Scripts/render-listening-demo.py` uses Pillow and ffmpeg to join both scene captures with titles, a mode transition, callouts and a licensed Kevin MacLeod recording. Attribution and download instructions are in `docs/MEDIA-CREDITS.md`; preserve the soundtrack’s CC BY 4.0 credit separately from the code’s MIT license. The app footage stays at 1x; the French scene enlarges the active speaker’s pane, rotating only the far-side enlargement upright while preserving the full app orientation. Input speech is aligned to measured file-audio pacing. Only the final MP4 and poster go in `docs/media/`. See `docs/DEMO.md` for capture limitations and `docs/PUBLISHING.md` for GitHub hosting.

- `Scripts/smoke-ipad-spoken.sh interpreter|en|ja [dialog|quick-reply|sustained]` runs against the installed Debug build on the device selected by `DEVICE_ID` with its saved key. It uses a known digitally mixed source, the live hardware microphone, normal voice processing and physical speaker playback. It checks the played buffer and spoken captions, copies the device log and terminates the saved PID. The quick-reply scenario requires macOS Daniel and Kyoko voices. The sustained scenario plays ten alternating turns with clean, room and noisy recordings.
- `python3 Scripts/compare-spoken-interpreters.py <new-output-dir> [--turns 1..40] [--quality clean|room|noisy]` sends the same paced fixture audio to one GPT-Live and two dedicated translation sessions. Requires ffmpeg, Python with websockets 15+ and an environment API key; saves each returned WAV and timestamped events for analysis. Caption text and the independently transcribed spoken WAV measure different outputs.
- `Scripts/make-smoke-wav.sh` creates a 24 kHz WAV smoke-test file.
- `Scripts/make-varied-dialog-audio.sh` regenerates bundled 40-turn EN/JA husband/wife argument smoke WAVs in clean, room, and noisy variants under `AdvancedListener/Resources/SmokeAudio`, using male English and female Japanese TTS voices and writing the exact/expected `dialog-reference.json` manifest used by log scoring. It defaults to local macOS `say`; set `ONLY_RESOURCE_BASE=dialog-ja-01` to regenerate one turn's three quality variants without churning the rest of the corpus. Set `TTS_PROVIDER=elevenlabs` with `ELEVENLABS_API_KEY` plus optional `ELEVENLABS_ENGLISH_VOICE_NAME`, `ELEVENLABS_JAPANESE_VOICE_NAME`, or voice-id overrides to pregenerate higher-quality fixtures outside the app. Never commit API keys; launch/test audio generation should pass them only through the process environment.
- `Scripts/smoke-file-audio.sh mac|ios [/path/to/file.wav]` builds and runs a smoke test using file audio instead of the microphone. When no file is passed, it generates `build/smoke.wav` and launches with that generated file's absolute path. `CONFIGURATION=Debug|Release` chooses the build configuration and defaults to Debug. For Mac smoke runs, `MAC_VARIANT=native|catalyst` chooses the destination, and `SMOKE_USE_SAVED_KEYCHAIN=1` validates the app's normal saved Keychain API key instead of requiring `OPENAI_API_KEY`. `SMOKE_SOURCE_LANGUAGE`, `SMOKE_TARGET_LANGUAGE`, and `SMOKE_CONVERSATION_MODE` pass ephemeral language/mode launch overrides for smoke variants.
- `Scripts/smoke-ipad-one-person-poor-audio.sh` builds, installs, and launches 1 Person mode Japanese <-> English on the device selected by `DEVICE_ID`, then plays bundled degraded Japanese TV-like WAV prompts through its own speaker while listening. It asserts one active authoritative bilingual transcription stream (allowing the one-time server-VAD capability reopen), both supported realtime translation sidecars, completed Sol reconciliations, Japanese Source entries, and English Translation entries, and terminates the launched device PID during cleanup.
- `Scripts/smoke-ipad-two-person.sh` builds, installs, and launches 2 People mode on the device selected by `DEVICE_ID`, then plays bundled mixed-language WAV prompts through its own speaker while listening. It asserts one active bilingual transcription stream (allowing the one-time server-VAD capability reopen) and two correctly oriented realtime translation sidecars, requires completed Sol reconciliations, checks both canonical speaker lanes, and scores logged text against `dialog-reference.json`. Source scoring uses English WER-derived accuracy or Japanese/other-script CER-derived accuracy. Character translation resemblance is diagnostic only; optional `SMOKE_SEMANTIC_JUDGE=1` uses `OPENAI_API_KEY` and a structured Sol judge. Latency scoring checks provisional and stable p95 thresholds.
- `Scripts/smoke-ipad-two-person-long.sh` runs the same 2 People iPad path with bundled 40-turn clean, room, noisy, or mixed dialog sequences in either EN/JA orientation. Its preserved default 320-second budget accommodates the roughly 275 seconds of clean fixture playback plus settling. Clean defaults require 90% average source accuracy, no turn below 60%, and 95% semantically acceptable translations; room/noisy defaults require 80% source accuracy and 90% semantic acceptance. It also requires all expected source/translation matches, no first-word drops, continuous audio/listener events, stable canonical p95 <= 3 seconds, and no global reconnects or stream endings. Hidden realtime-translation deltas are evidence only and have no UI latency acceptance gate. Set `SMOKE_REQUIRE_SEMANTIC_JUDGE=1` to fail if the external judge cannot run.
- `Scripts/smoke-ipad-hold-to-speak.sh` builds, installs, and launches the app on the device selected by `DEVICE_ID`, then runs both hold-to-speak phrase directions with bundled speaker audio through the real mic path. Supported directions should log `phrase.audio.realtime_played`; unsupported output or translator failure should produce Sol translation text and `phrase.audio.fallback_played`. The script always terminates the launched device PID during cleanup.
- `Scripts/smoke-ipad-unsupported-output.sh` runs a one-direction English -> Arabic hold test and requires the unsupported-output Sol plus TTS fallback path.
- `Scripts/xcode-launch-logs.sh list` lists saved Xcode launch `.xcresult` bundles.
- `Scripts/xcode-launch-logs.sh show latest` extracts the newest saved Xcode run console, with a launch-activity fallback when Xcode saved no console payload.

Before handing off runtime work, look for a way to smoke test it locally. Prefer the Mac file-audio path when possible: generate or download a short speech WAV, launch with `ADVANCED_LISTENER_AUTO_START=1`, capture `ADVANCED_LISTENER_SMOKE_LOG`, and check app-level diagnostic events instead of treating generic CFNetwork socket messages as the failure.

After any automated test or manual repro that enables Listen mode, confirm the app is stopped or terminated before handing off. Auto-start tests using `ADVANCED_LISTENER_AUTO_START=1` must register cleanup before launch and run it on success, failure, interrupt, and log-copy failure: kill the launched macOS app PID, run `xcrun simctl terminate` for iOS simulator runs, and for physical devices save the `devicectl` launch JSON PID and terminate it with `xcrun devicectl device process terminate --device <device-id> --pid <pid>` or `Scripts/terminate-device-listen.sh <device-id> <launch-json>`.

## Common Commands

```sh
xcodebuild test -project AdvancedListener.xcodeproj -scheme AdvancedListener -destination 'platform=iOS Simulator,name=iPhone 15 Pro,OS=17.5'
```

```sh
xcodebuild build -project AdvancedListener.xcodeproj -scheme AdvancedListener -destination 'platform=macOS,variant=Mac Catalyst'
```

```sh
xcodebuild build -project AdvancedListener.xcodeproj -scheme AdvancedListener -destination 'platform=macOS'
```

```sh
xcodebuild test -project AdvancedListener.xcodeproj -scheme AdvancedListener -destination 'platform=macOS'
```

```sh
xcodebuild build -project AdvancedListener.xcodeproj -scheme AdvancedListener -destination "id=$DEVICE_ID"
```

```sh
Scripts/make-varied-dialog-audio.sh
```

```sh
Scripts/smoke-file-audio.sh mac
```

```sh
OPENAI_API_KEY=sk-... Scripts/smoke-file-audio.sh mac build/smoke.wav
```

```sh
MAC_VARIANT=native SMOKE_USE_SAVED_KEYCHAIN=1 SMOKE_SECONDS=40 Scripts/smoke-file-audio.sh mac build/smoke.wav
```

```sh
Scripts/smoke-ipad-one-person-poor-audio.sh
```

```sh
Scripts/smoke-ipad-two-person.sh
```

```sh
Scripts/smoke-ipad-two-person-long.sh
```

```sh
SMOKE_AUDIO_QUALITY=noisy Scripts/smoke-ipad-two-person-long.sh
```

```sh
SMOKE_SOURCE_LANGUAGE=ja SMOKE_TARGET_LANGUAGE=en SMOKE_SPEAKER_TEST_AUDIO_SEQUENCE=two-person-ja-en Scripts/smoke-ipad-two-person.sh
```

```sh
SMOKE_SOURCE_LANGUAGE=en SMOKE_TARGET_LANGUAGE=ja SMOKE_SPEAKER_TEST_AUDIO_SEQUENCE=two-person-en-ja Scripts/smoke-ipad-two-person.sh
```

```sh
Scripts/smoke-ipad-hold-to-speak.sh
```

```sh
Scripts/smoke-ipad-unsupported-output.sh
```

```sh
Scripts/xcode-launch-logs.sh show latest
```

## Crash Logs

For connected iPhones, `devicectl` can read device crash logs directly:

```sh
xcrun devicectl device info files --device <device-id> --domain-type systemCrashLogs --columns '*'
xcrun devicectl device copy from --device <device-id> --domain-type systemCrashLogs --source <CrashFile.ips> --destination CrashLogs/<CrashFile.ips>
```

Keep `CrashLogs/` local and untracked.
