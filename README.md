# Advanced Listener

**Real-time translation built for quality, powered by OpenAI's latest live voice technology.**

**Why tho?**  
  
I live in Japan and often I don't always want to use an app for speaking translations, it's annoying for other people.  My favorite mode for this app is where I just quitely pull it out and slap it on the table. (the app, I mean).  It's completely silent and passive. The conversation happens naturally and I can look down to verify I'm understanding things correctly if needed.  Less friction and perfect for when I'm at an important meeting and people are talking fast in Japanese.
  
That said, you can turn on modes where it will translate one side, or both as well.

I've been tweaking this for about six months, adjusting and switching it to use better models as they come out.  I have no plans to put it in the app store or anything, because it requires an expensive to use OpenAI API key I doubt it's the solution most people wan tto use.  it's just something that works for me so might as well put it on github.

This is a native app for **iPhone, iPad, and Mac** that combines continuous listening, corrected bilingual captions, spoken interpretation, and language study. It uses **GPT-Live 1.1** for experimental two-way voice interpretation, **GPT-Realtime-Translate** for dedicated translation streams, and additional AI processing to check and refine the conversation. The goal is top-tier real-time translation, with quality taking priority over API cost.

**Follow the conversation without interrupting it.** Turn on **Listen** in the **1 Person** view and leave spoken output on **Silent**. The people you are with can keep talking naturally while you read the original speech and its translation. No passing the device around or asking everyone to take turns pressing a button.

**The app is free and MIT licensed. OpenAI usage can cost around US$5 an hour or more.** You bring your own API key and pay OpenAI directly. Multiple streams and extra correction work add up, even in Silent mode. See [models and cost](#models-and-cost) before leaving it running.

**[Watch the demo](#see-it)** · **[Features](#what-it-does)** · **[Models and cost](#models-and-cost)** · **[Build from source](#build-and-run)** · **[Safety](#safety)**

## See it

**They talk. You follow along.** Two real app demos with natural OpenAI voices and music—sound on:

<a href="docs/media/listening-demo.mp4"><img src="docs/media/listening-demo-poster.png" alt="Watch 1 Person English/Japanese listening and 2 People French/English conversation" width="900"></a>

[Play or download the movie](docs/media/listening-demo.mp4).

First, a short **English/Japanese argument in 1 Person / Silent mode**: she asks him to choose, and he chooses his retro computers. Then, **French/English in 2 People mode**, with different voices: a repairer and customer discuss his father's old radio. The far side of the app faces the person across the table.

Both scenes process prerecorded **OpenAI-generated voices** through the real app. Footage runs at normal speed and captions are unedited. The movie enlarges the active side for readability; the full app view keeps its actual orientation. [Demo notes](docs/DEMO.md) · [Music credit and license](docs/MEDIA-CREDITS.md).

Actual app UI with **authored sample text**. These screenshots illustrate the interface; they are not recordings of live translation or an accuracy benchmark.

| Listen and read | Talk face to face | Study a phrase |
| --- | --- | --- |
| [![Source and translation panes](docs/images/listening.png)](docs/images/listening.png) | [![Two-person view with the upper pane rotated](docs/images/conversation.png)](docs/images/conversation.png) | [![Japanese phrase explained in Study](docs/images/study.png)](docs/images/study.png) |

<details>
<summary>Animated tour of the three sample screens</summary>

<img src="docs/images/walkthrough.gif" alt="A slideshow of listening, face-to-face conversation, and phrase study" width="480">

This is a screenshot slideshow, not a real-time performance demonstration.

</details>

The app opens with a brief [name and version screen](docs/images/welcome.png); tap it to continue immediately.

## What it does

- **Listen continuously.** Read the original speech and its translation in separate panes. Recent captions can be corrected as more context arrives.
- **Talk face to face.** The 2 People view turns the upper pane toward the other person. Each person sees their side of the conversation.
- **Choose what you hear.** Stay silent, hear translations in one language, or try the experimental two-way spoken interpreter.
- **Hold to speak.** When live listening is stopped, hold a phrase button, speak, and release to translate and play the result.
- **Study what you heard.** Long-press a transcript or translation bubble to Speak, Copy, or Study. Ask follow-up questions about meaning, grammar, or usage.
- **Give it context.** Add the conversation topic, names, or specialist terms to help recognition and translation.
- **Keep a local transcript.** Text-only conversation logs are saved on your device by default and can be disabled in Settings.

Spoken interpretation and corrected captions can use different wording. Language support varies by feature, and noisy audio, overlapping speakers, names, and numbers can still cause mistakes.

## Speak and listen at the same time

Select **Two-way interpreter** in the speaker menu for continuous spoken interpretation. It uses **GPT-Live 1.1**, which can **listen while it speaks**—full duplex. The microphone continues feeding audio while a translation plays, so people can keep talking instead of waiting for the app to finish each reply. [OpenAI's GPT-Live guide](https://developers.openai.com/api/docs/guides/live).

A turn-based system commonly uses **VAD (voice activity detection)** to decide when speech starts or stops, then takes a turn responding. A pause can be mistaken for the end of a thought, and renewed speech can interrupt a response. GPT-Live's continuous input/output avoids requiring that strict listen-then-speak rhythm. It is not a promise of zero interruptions or perfect handling of overlapping speakers. The separate caption pipeline still detects boundaries to organize and correct text. [VAD documentation](https://developers.openai.com/api/docs/guides/realtime-vad).

Full duplex applies while live interpretation is running. Stopping, muting input, or backgrounding without Background Mode ends or pauses listening; manually playing a bubble also temporarily pauses the microphone.

## Why not just use ChatGPT Voice?

**Try ChatGPT Voice first if you mainly want spoken translation at a predictable price.** For example, ask it: “Interpret between Japanese and English. Translate what each person says without answering their questions.” This is a suggested workflow, not a promise of perfect interpretation.

As of **December 1, 2026**, ChatGPT's **Live** voice option also uses GPT-Live 1.1 on Plus and can speak and listen simultaneously. Full duplex is not exclusive to this app. Plus includes **3 hours of Live in Chat per rolling 24 hours**, subject to the current plan and availability rules. [ChatGPT Voice](https://help.openai.com/en/articles/20001274-chatgpt-voice).

| | ChatGPT Voice | Advanced Listener |
| --- | --- | --- |
| Cost | Plus is **US$20/month**; Voice is included within its limits. | Free source; metered OpenAI API usage can be **about US$5/hour or more**. |
| Best fit | Spoken interpretation, general conversation, and follow-up questions in one existing app. | Quietly following other people, with dedicated original/translation panes, a face-to-face layout, local text logs, and phrase Study controls. |
| Setup | Sign in to ChatGPT and open Voice. | Build the app and supply an API key with access to its models. |
| Control | ChatGPT's interface, models, and plan limits. | Open source Swift code, explicit model selections, context and terminology hints. |

At roughly $5/hour, **four hours of API use can cost as much as a month of Plus**; 30 hours could be $150 or more. That's a budget comparison, not equivalent usage allowances or a measured bill. If the dedicated interface isn't valuable to you, ChatGPT may be the better choice. [Plus pricing](https://help.openai.com/en/articles/6950777-what-is-chatgpt-plus).

Both can make transcription and translation mistakes. No head-to-head test establishes that this app is more accurate. ChatGPT and API billing remain separate; eligible Pro/Business subscriptions may offer API credit benefits, but those are not unlimited API use. This app uses API-key billing, not a ChatGPT login. [Billing and credits](https://help.openai.com/en/articles/9039756-managing-billing-for-chatgpt-and-the-api-platform).

## Models and cost

Model selections were checked against [OpenAI's model catalog](https://developers.openai.com/api/docs/models/all) on **December 1, 2026**. The app combines:

| Job | Model |
| --- | --- |
| Experimental two-way spoken interpreter | **[GPT-Live 1.1](https://developers.openai.com/api/docs/models/gpt-live-1.1)** — OpenAI's latest GPT-Live release as of December 1, 2026; it can listen while speaking. |
| Dedicated streaming translation | **[GPT-Realtime-Translate](https://developers.openai.com/api/docs/models/gpt-realtime-translate)** — translated speech and text while the original speaker is still talking. |
| Continuous source transcription | **GPT-Live-Transcribe** |
| Bounded recovery transcription / hold-to-speak input | **GPT-Transcribe** |
| Contextual corrections, final caption translation, and Study | **[GPT-6.2 Sol](https://developers.openai.com/api/docs/models/gpt-6.2-sol)** |
| Optional cloud bubble speech | **GPT-Realtime-2.1 mini**, streaming through the Realtime API |

The spoken modes use different output paths: the two-way interpreter replaces the fixed-language translation streams. Both keep the source transcriber and caption correction running. Recent speech is checked against conversation context and translation evidence; uncertain passages can get another transcription pass. That extra work is intentional: the aim is to preserve meaning and produce a useful conversation record.

**Budget for roughly US$5/hour or more, depending on the mode and usage.** At the [published rates](https://developers.openai.com/api/docs/pricing) checked December 1, 2026, one live transcriber plus two translation streams works out to **$5.10/hour for those audio streams alone**: `60 × ($0.017 + 2 × $0.034)`. Sol correction, recovery transcription, study, and additional speech requests cost extra. This is an estimate, not a measured total or a spending cap; the interpreter mode has a different cost profile.

ChatGPT and API billing are separate. Watch your OpenAI usage dashboard and stop listening when finished. Model names and prices can change; the current app selections are in [`OpenAIModels`](AdvancedListener/Models.swift).

## Build and run

**Source-only release:** build it yourself in Xcode using the steps below.

You need a Mac with Xcode, an internet connection, and an OpenAI API account with billing and access to the models used by the app. Deployment targets are **iOS/iPadOS 17+** and **macOS 14+**. The project uses Swift 6; documentation previews were built with Xcode 27.2.

1. Download or clone this repository and open `AdvancedListener.xcodeproj`.
2. Select the **AdvancedListener** scheme and a simulator, **My Mac**, or your device.
3. For a physical device, select **your own development team** in Signing & Capabilities. Change the app and test bundle identifiers to unique identifiers if provisioning requires it. No development team is selected in the public project.
4. Build and run. Enter your OpenAI API key in the app; it is saved in Keychain.
5. Choose your two languages and tap **Start Listening**. Allow microphone access when prompted. Stop listening when finished.

Use the speaker menu beside the view selector to choose spoken output. Background listening is off by default; enabling **Background Mode** allows microphone and API usage to continue while the app is in the background.

The fixed model IDs are in [`OpenAIModels`](AdvancedListener/Models.swift). A funded key alone does not guarantee access to every model. Model availability, pricing, and API behavior may change.

## Safety

It's reasonable to be cautious about an app that uses your microphone and API key, so a bit about me:

I'm **Seth A. Robinson**. I've written more than 50 games and utilities over the last 35 years. You can browse my work at [RTsoft](https://www.rtsoft.com/), see my [other open-source projects](https://github.com/SethRobinson), or read about [Robinson Technologies](https://en.wikipedia.org/wiki/Robinson_Technologies). I've lived in Japan for over twenty years and keep making tools to help me get by here. This is one of them.

This release is source only, so you can inspect the code and compile it yourself. Here's what happens to your data:

- Your API key is stored in the device's Keychain. You can delete it in Settings.
- Audio and relevant text are sent **directly to OpenAI** for cloud features. There is no developer-operated relay server.
- Conversation logs are local text files. Local storage does **not** mean cloud processing is offline or that OpenAI has no retention.
- Bubble speech uses an installed Apple voice by default. Cloud speech is optional, and device speech may fall back to OpenAI if no matching voice is available.
- Use the app with the knowledge and permission of the people being recorded.

See [data handling and privacy](docs/PRIVACY.md) for more detail. Never attach API keys, private conversations, or unreviewed diagnostic logs to a public issue.

## Development

```sh
xcodebuild test -project AdvancedListener.xcodeproj \
  -scheme AdvancedListener -destination 'platform=macOS'
```

The project includes synthetic Japanese/English audio fixtures and device smoke-test scripts. Some tests use paid APIs. See [`AGENTS.md`](AGENTS.md) for architecture, model choices, automation options, and cleanup requirements.

To regenerate the sample screenshots without an API key:

```sh
python3 Scripts/capture-readme-media.py
```

See [publishing and media notes](docs/PUBLISHING.md) for the secret scan and screenshot workflow.

## License

Source code: [MIT](LICENSE). The demo soundtrack is separately licensed under CC BY 4.0; see [media credits](docs/MEDIA-CREDITS.md).

## AI Disclosure

This project was developed with significant assistance from AI tools. I mean, you can still blame me (Seth) for bugs, but I just wanted to mention it.

## Credits

Created by Seth A. Robinson - [Homepage](https://www.rtsoft.com/) | [Blog](https://www.codedojo.com/) | [Twitter](https://twitter.com/rtsoft) | [Bluesky](https://bsky.app/profile/rtsoft.com) | [Mastodon](https://mastodon.gamedev.place/@rtsoft)

Also check out [Universal Game Translator Live](https://github.com/SethRobinson/UGTLive) for translating games and other screen content on Windows, and [Patchy](https://github.com/SethRobinson/Patchy), my free image editor.

Demo music: “Life of Riley” by Kevin MacLeod ([incompetech.com](https://incompetech.com/music/royalty-free/index.html?isrc=USUAN1400054)), [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/); excerpted, faded and mixed beneath speech.
