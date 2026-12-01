# Advanced Listener Agent Notes

Advanced Listener is a SwiftUI app by Seth A. Robinson for iPhone, iPad, Mac Catalyst, and native macOS. It is a personal BYOK OpenAI language-listening tool: the API key is stored in Keychain, audio is captured or replayed from a file, and the UI shows live transcription, live translation, hold-to-speak phrase translation, transcript-bubble speech, and study responses.

## Shared project memory

Read this file before inspecting other files, running commands, planning, or taking any other project action at the start of each new task or thread. Then read `agents_local.md` if it exists. Continue follow-up replies as the same task. Reread the instructions if the repository or working directory changes, this file changes, or you lose its contents from context.

Use this file as the shared project memory. The only project instruction that may live in hidden or vendor-specific memory is the reminder to read this file first. Record build and test commands, conventions, decisions, pitfalls, and preferences here or in a linked feature guide. Correct stale information when you find it. Mark temporary workarounds and uncertain findings as such.

Keep this file around 30 KB. Keep shared rules, workflows, and a feature index here. Put feature details in `docs/<topic>.md`. Read the linked guide before working on that feature. Update it when you finish and keep each index entry to one or two lines covering the location and the constraint that's easy to miss. Update any instructions affected by a change in the same commit.

Keep checkout and developer notes in the ignored `agents_local.md`. Examples include local build machines, SSH destinations, and signing setup. Use `agents_secret.md` for local notes that require authentication details. Keep both files out of Git.

## Writing

Use everyday language and name what the app does. Drop sales pitches, filler, and generic AI phrasing. Avoid em dashes. Use a period, comma, or parentheses where the sentence needs a break. Preserve the author's voice, technical names, and license terms.

## Testing

Design automated tests for new features and bug fixes when possible. For audio changes, also check the behavior through the app. See the smoke test instructions below.

## Security

Never commit sensitive data, including credentials, tokens, passwords, private keys, cookies, customer data, private personal information, and machine-specific authentication material. Keep secrets out of commit messages, logs, issues, pull requests, generated documentation, and tracked files. Review staged changes for secrets before each commit.

## Safety

Never run a recursive or wildcard delete against a bare variable or a target that depends on the current directory. This applies to `rm -rf`, `rmdir /s`, `del /s`, `Remove-Item -Recurse`, `remove_all`, and `removeRecursively`. Use a verified absolute parent and a bounded target.

## Computer control

- Ask before reading, writing, or clearing the user's clipboard. Wait for an explicit yes in the current conversation. This includes `Set-Clipboard`, `clip`, `Get-Clipboard`, clipboard permission grants, and copying text for a later paste. To supply text for the user to paste, give them a file and its full path.
- Desktop screenshots and desktop input require express permission in the current request. This includes Computer Use, UI automation, SendInput, clicks, and typing, even through an MCP wrapper. Permission to inspect an app, compare behavior, complete a task, or work autonomously does not grant desktop control.
- Within the requested task, use an application's MCP to inspect, create, edit, validate, or export content without another permission question. Direct application scripting, such as Photoshop's COM `DoJavaScript`, is allowed when it does not capture or drive the desktop.

## Git

Use a local Git repository. Initialize one when needed and commit completed features and fixes locally. Never add OpenAI, Codex, Claude, or any other AI assistant as a commit co-author. Push only when the user explicitly asks for a push. A request to commit authorizes a local commit only.

## Feature index

- [Live listening, interpretation, and Study](docs/LISTENING.md): start with `ListenerViewModel.swift`. Keep microphone input active during live interpretation and pause it for manual bubble playback.
- [Demo recording](docs/DEMO.md): capture both scenes through the real app and keep the live captions in the edit.
- [Data handling](docs/PRIVACY.md): microphone audio goes to OpenAI. Saved conversation logs contain text.
- [Publishing](docs/PUBLISHING.md) and [media credits](docs/MEDIA-CREDITS.md): clear public signing details, preserve music credits, and link the README play button to the published MP4 using the commit-pinned playback URL.

## Project Shape

- Public-facing setup and feature documentation lives in `README.md`, with data handling in `docs/PRIVACY.md` and publication notes in `docs/PUBLISHING.md`. The source code uses the MIT license.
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
- OpenAI caption correction, recovery transcription, Study, and cloud speech code lives in `AdvancedListener/Services/OpenAIHTTPService.swift`. Cloud TTS uses chunked 24 kHz PCM streaming rather than waiting for the complete response.
- Apple speech voice selection and on-device `AVSpeechSynthesizer` playback live in `AdvancedListener/Services/SystemSpeechSynthesizer.swift`. Create a fresh synthesizer for every utterance: reusing one across the live microphone's `playAndRecord` -> `playback` -> `playAndRecord` audio-session cycles causes later utterances to become truncated or garbled on physical iOS devices.
- Mic/file audio capture and 24 kHz mono PCM16 conversion live in `AdvancedListener/Services/AudioCaptureEngine.swift` and `AdvancedListener/Services/PCMConverter.swift`. iOS live capture defaults to `playAndRecord`/`voiceChat`, requests voice processing with AGC, preserves external headset routes and otherwise prefers the built-in mic when available, and sets input gain to maximum when the active route exposes gain control. While live microphone listening is active, `ListenerViewModel` monitors audio chunk liveness and restarts capture if the engine is running but stops delivering buffers. Launch automation can set `ADVANCED_LISTENER_AUDIO_CAPTURE_PROFILE=measurement` for self-speaker smoke tests where iOS echo cancellation would otherwise suppress the test audio.
- Local text-only conversation log persistence lives in `AdvancedListener/Services/ConversationLogStore.swift` and stores one JSON file per conversation session under Application Support.
- API keys must stay out of git; use Keychain or launch environment injection only.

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
