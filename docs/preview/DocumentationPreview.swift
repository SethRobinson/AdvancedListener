// Appended to ListenerViewModel.swift ONLY in a temporary documentation build.
// This fixture is not a member of the app target. No API key or microphone is used.
// Text is authored sample content, not recorded model output.
extension ListenerViewModel {
    func loadDocumentationPreview() {
        let mode = ProcessInfo.processInfo.environment["LISTENER_DOCUMENTATION_SCENE"] ?? "listening"
        settings.sourceLanguageID = "ja"
        settings.targetLanguageID = "en"
        settings.conversationLoggingEnabled = false
        settings.backgroundListeningEnabled = false
        settings.conversationMode = mode == "conversation" ? .twoPerson : .standard
        settings.setTranscriptFontSize(24)
        hasAPIKey = true // Display the UI only; initialization skips all credential access.

        let japanese = LanguageOption.option(for: "ja")
        let english = LanguageOption.option(for: "en")
        let baseDate = Date(timeIntervalSince1970: 1_796_083_200)
        let samples: [(String, String, Bool)] = mode == "conversation" ? [
            ("この近くに、おすすめのカフェはありますか？", "Is there a café nearby you'd recommend?", false),
            ("はい。川沿いに静かなカフェがあります。", "Yes. There's a quiet café by the river.", true),
            ("歩いて行けますか？", "Can we walk there?", false),
            ("もちろん。ここから五分くらいです。", "Of course. It's about five minutes from here.", true)
        ] : [
            ("今日は京都の小さな商店街を歩いています。", "Today we're walking through a small shopping street in Kyoto.", true),
            ("このお店は、百年以上前からお茶を売っています。", "This shop has been selling tea for more than a hundred years.", true),
            ("せっかくなので、抹茶を飲んでいきましょう。", "Since we're here, let's stop for some matcha.", true),
            ("お茶を飲みながら、少し休憩しましょう。", "Let's take a short break over some tea.", true)
        ]
        entries = samples.enumerated().flatMap { index, sample in
            let (ja, en, japaneseSpeaker) = sample
            let side: ConversationSide = mode == "conversation" && !japaneseSpeaker
                ? .targetSpeaker : .sourceSpeaker
            return TranscriptTurn(
                createdAt: baseDate.addingTimeInterval(Double(index * 12)),
                sourceLanguage: japaneseSpeaker ? japanese : english,
                targetLanguage: japaneseSpeaker ? english : japanese,
                sourceText: japaneseSpeaker ? ja : en,
                translatedText: japaneseSpeaker ? en : ja,
                isFinal: true,
                speakerSide: side
            ).transcriptEntries
        }
        transcriptRevision += 1
        if mode == "study" {
            studyTitle = "Study"
            studyStatusText = "Japanese → English"
            studyMessages = [
                StudyChatMessage(role: .user, text: "せっかくなので、抹茶を飲んでいきましょう。"),
                StudyChatMessage(role: .assistant, text: """
                **Meaning**
                “Since we're here, let's stop for some matcha.”

                **せっかくなので**
                “Since we have this opportunity…” It suggests making the most of a special chance.

                **飲んでいきましょう**
                飲む (to drink) + ていく + ましょう (let's).
                Here, it means having a drink before continuing on our way.

                **Try another example**
                せっかくなので、写真を撮りましょう。
                “Since we're here, let's take a photo.”
                """)
            ]
        }
    }
}
