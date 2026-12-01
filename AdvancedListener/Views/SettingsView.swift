import SwiftUI

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var viewModel: ListenerViewModel
    @State private var isShowingSystemLogs = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Languages") {
                    Picker("Source", selection: $settings.sourceLanguageID) {
                        ForEach(LanguageOption.supported) { language in
                            Text(language.displayName).tag(language.id)
                        }
                    }

                    Picker("Target", selection: $settings.targetLanguageID) {
                        ForEach(LanguageOption.supported) { language in
                            Text(language.displayName).tag(language.id)
                        }
                    }
                }

                Section("Voice") {
                    Picker("Speech output", selection: $settings.speechOutputMode) {
                        ForEach(SpeechOutputMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }

                    if settings.speechOutputMode == .openAI {
                        TextField("OpenAI voice", text: $settings.ttsVoice)
                            .listenerTextInputPlain()
                            .autocorrectionDisabled()
                    }

                    VStack(alignment: .leading) {
                        Text("Speech speed: \(ttsSpeedBinding.wrappedValue, specifier: "%.2f")x")
                        Slider(value: ttsSpeedBinding, in: 0.25...(settings.speechOutputMode == .openAI ? 1.5 : 4.0), step: 0.05)
                    }
                    VStack(alignment: .leading) {
                        Text("Spoken output boost: \(settings.spokenOutputGain, specifier: "%.1f")x")
                        Slider(value: spokenOutputGainBinding, in: 1.0...5.0, step: 0.25)
                    }
                    Text(speechOutputDescription)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("Display") {
                    VStack(alignment: .leading) {
                        Text("Transcript font size: \(settings.transcriptFontSize, specifier: "%.0f") pt")
                        Slider(value: transcriptFontSizeBinding, in: 14.0...30.0, step: 1.0)
                    }
                }

                Section("Listening") {
                    Toggle("Background Mode", isOn: $settings.backgroundListeningEnabled)
                    Text("When enabled, listening can continue while the app is not in the foreground. This keeps using the microphone and your OpenAI API key until you stop listening.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("Recognition & Translation") {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Conversation Context")
                            .font(.subheadline.weight(.medium))
                        TextEditor(text: $settings.conversationContext)
                            .frame(minHeight: 90)
                        Text("Optional subject, situation, or background that helps recognize ambiguous speech.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Names / Terms")
                            .font(.subheadline.weight(.medium))
                        TextEditor(text: $settings.namesAndTerms)
                            .frame(minHeight: 90)
                        Text("Separate names and specialist terms with commas or new lines.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }

                Section("Conversation Logs") {
                    Toggle("Save Conversation Logs", isOn: $settings.conversationLoggingEnabled)
                    Text("Logs are stored locally as text-only conversation files for later study.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("Models") {
                    TextField("Study model", text: $settings.studyModel)
                        .listenerTextInputPlain()
                        .autocorrectionDisabled()
                    LabeledContent("Live transcription", value: OpenAIModels.liveTranscription)
                    LabeledContent("Live translation", value: OpenAIModels.liveTranslation)
                    LabeledContent("Final reconciliation", value: OpenAIModels.translation)
                }

                Section("Study Prompt") {
                    TextEditor(text: $settings.studyPromptTemplate)
                        .font(.body.monospaced())
                        .frame(minHeight: 220)
                }

                Section("API Key") {
                    Button(role: .destructive) {
                        viewModel.deleteAPIKey()
                        dismiss()
                    } label: {
                        Label("Delete Stored API Key", systemImage: "trash")
                    }
                }

                Section("Diagnostics") {
                    Button {
                        viewModel.refreshDiagnosticLog()
                        isShowingSystemLogs = true
                    } label: {
                        Label("System Logs", systemImage: "doc.text.magnifyingglass")
                    }
                }
            }
            .navigationTitle("Settings")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
        }
        .sheet(isPresented: $isShowingSystemLogs) {
            DiagnosticLogView()
        }
    }

    private var ttsSpeedBinding: Binding<Double> {
        Binding(
            get: { settings.speechOutputMode == .openAI ? min(1.5, settings.ttsSpeed) : settings.ttsSpeed },
            set: { settings.setTTSSpeed($0) }
        )
    }

    private var spokenOutputGainBinding: Binding<Double> {
        Binding(
            get: { settings.spokenOutputGain },
            set: { settings.setSpokenOutputGain($0) }
        )
    }

    private var transcriptFontSizeBinding: Binding<Double> {
        Binding(
            get: { settings.transcriptFontSize },
            set: { settings.setTranscriptFontSize($0) }
        )
    }

    private var speechOutputDescription: String {
        switch settings.speechOutputMode {
        case .onDevice:
            "Bubble speech uses the highest-quality installed Apple voice matching the text language. It starts quickly and does not make a speech API request. Output boost still applies to translated realtime and fallback audio."
        case .openAI:
            "Bubble speech streams AI-generated audio from OpenAI so playback can begin before the complete response arrives. Cloud speech supports speeds up to 1.5x."
        }
    }

}

private extension View {
    @ViewBuilder
    func listenerTextInputPlain() -> some View {
        #if canImport(UIKit)
        textInputAutocapitalization(.never)
        #else
        self
        #endif
    }
}
