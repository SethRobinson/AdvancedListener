# Data handling

Advanced Listener is a bring-your-own-key OpenAI client. This describes the source in this repository; it is not a claim that cloud processing is private to your device.

## API key

The app saves the key in Apple Keychain using `AfterFirstUnlockThisDeviceOnly` accessibility. Requests authenticate directly with OpenAI. The Settings screen can delete the saved key. Never put a real key in source code, an Xcode shared scheme, an issue, or a screenshot.

## What leaves the device

Live listening and hold-to-speak send audio to OpenAI. Depending on the selected feature, requests also include transcripts, recent conversation context, configured names and terms, language choices, translation candidates, or selected study text and follow-up messages. OpenAI cloud speech sends text for speech generation.

The app has no developer-operated relay server. OpenAI's own terms and [API data controls](https://developers.openai.com/api/docs/guides/your-data) apply. A request using `store=false` does not by itself guarantee zero retention by the service.

## What stays on the device

Settings are stored locally. Conversation logging is enabled by default and saves text-only JSON files in Application Support. View and delete saved conversations through **View Logs**, or disable future logging in Settings. Existing logs are not deleted simply by turning logging off. Device or computer backups may include local application data.

During live listening, a bounded rolling audio buffer is kept in memory for transcription recovery. Normal conversation logs do not contain audio. Developer automation can explicitly write audio dumps and detailed diagnostics; treat those exports as potentially sensitive.

Installed Apple speech voices run on the device. If no matching voice is available, device speech can fall back to cloud speech when an API key is available.

## Microphone and background use

The microphone is used while listening or holding a phrase button. Background Mode is off by default. When enabled, listening and paid API requests can continue after switching apps or locking the device. Stop listening when finished.

Before recording or translating other people, explain what the app does and obtain appropriate permission. Review diagnostic files before sharing them; they may contain conversation text, file paths, or service identifiers.
