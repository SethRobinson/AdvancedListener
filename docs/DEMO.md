# Listening demo

The movie has two short, fictional scenes:

1. **1 Person / Silent, English ↔ Japanese:** a three-line argument about retro computers. She asks for a divorce and makes him choose; he chooses the machines. Cedar and Marin provide the voices.
2. **2 People / Silent, French ↔ English:** a radio repairer and customer discuss restoring his father's radio while preserving the scratched tuning knob. Coral and Ash provide a different pair of voices. The app's upper pane faces the person across the table.

All voices are **AI-generated performances**, not recordings of real people. The first scene includes an angry delivery and a divorce threat; the second is a quiet shop conversation. The music is a licensed professional recording; see [media credits](MEDIA-CREDITS.md).

## What the recording shows

- The real app processes prerecorded OpenAI speech through its paced file-audio input and live APIs. This demonstrates the network pipeline, not microphone performance in a noisy room.
- The app footage stays at normal speed with no replacement captions. Startup is trimmed and the last frame may be held briefly when the simulator stops emitting new frames.
- Speech is mixed into the movie afterward, aligned to the measured file-input start and pacing. The licensed music is reduced beneath the dialogue and is not sent to the recognizer.
- Title cards and explanatory callouts sit outside the app screen. The landscape edit shows the full portrait app beside enlarged live captions. In the second scene, the enlargement follows the speaking side; the far-side crop is rotated upright and labeled, while the full app retains its actual orientation. A Debug-only simulator hook selects a larger caption font; it does not supply transcript text or translations.
- The app selects GPT-Live-Transcribe, GPT-Realtime-Translate and GPT-6.2 Sol for both silent listening demonstrations. The movie's source voices are generated separately with GPT-Realtime-2.1.

## Caption fixes and checks

An earlier Kyoto demo exposed a truncated recovery-audio window and a later source/translation swap. The app now preserves manual-commit audio ranges, keeps both language hints in recovery, freezes older unrelated turns, and checks language orientation against the original/recovered ASR evidence. Regression tests cover these cases. Replaying the original six-turn recording restored the missing opening Japanese phrase without any language swaps.

`Scripts/check-listening-demo.py` checks each capture against its own script: three alternating utterances in the first scene, four in the second. It joins only adjacent same-language bubbles when pauses split a line, then checks source-text resemblance, translations, language flips, API failures, and correct speaker lanes in 2 People mode. The finished movie is also reviewed visually. These checks validate the staged examples; they do not establish perfect accuracy or superiority over ChatGPT Voice.

## Reproduce

Requires Xcode with an iPad-compatible simulator runtime, ffmpeg, and Python with Pillow and websockets 15+. Both voice generation and live capture incur OpenAI API charges. Models must be available to the API project.

```sh
python3 -m venv build/media-env
build/media-env/bin/pip install pillow 'websockets>=15'
```

Provide `OPENAI_API_KEY` through your process environment, then generate both scenes:

```sh
build/media-env/bin/python Scripts/make-demo-voices.py --scene retro
build/media-env/bin/python Scripts/make-demo-voices.py --scene french
```

The generator checks the returned speech transcript against the script and rejects takes that answer or paraphrase it. `--turns 2,3` regenerates only selected turns. Review the actual generated audio as well; transcript agreement alone does not establish pronunciation or performance quality.

Build and capture the normal Debug simulator app:

```sh
xcodebuild build -project AdvancedListener.xcodeproj -scheme AdvancedListener \
  -configuration Debug -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath build/DemoCapture CODE_SIGNING_ALLOWED=NO
python3 Scripts/capture-listening-demo.py --scene retro --large-captions
python3 Scripts/capture-listening-demo.py --scene french --large-captions
python3 Scripts/check-listening-demo.py build/listening-demo/retro/diagnostics.jsonl
python3 Scripts/check-listening-demo.py build/listening-demo/french/diagnostics.jsonl
```

Download the licensed soundtrack using the command in [media credits](MEDIA-CREDITS.md), then render:

```sh
build/media-env/bin/python Scripts/render-listening-demo.py
```

Voice generation and capture can instead read a saved key via an explicit `--keychain-service` argument. The key is never printed or written into source. Capture uses a disposable simulator, terminates the app, and deletes the simulator on success, failure, or interruption. Each scene uses its own `build/demo-voices/<scene>/` and `build/listening-demo/<scene>/` directories. Raw speech, footage, timing, and diagnostics remain in ignored `build/`; only the final movie, poster and credit/documentation files are prepared for publication.

Review the entire movie, audio sync, voice performance and captions after each capture. No scripts upload anything. See [GitHub hosting instructions](PUBLISHING.md#readme-video-hosting).
