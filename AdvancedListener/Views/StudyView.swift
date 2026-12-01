import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

struct StudyView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var viewModel: ListenerViewModel

    @State private var followUpText = ""

    private let bottomID = "study-bottom"

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                statusBar
                Divider()
                messagesView
                Divider()
                composer
            }
            .background(Color.listenerGroupedBackground)
            .navigationTitle(viewModel.studyTitle)
            .listenerInlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .listenerTrailingToolbar) {
                    Button("Done") {
                        viewModel.closeStudy()
                        dismiss()
                    }
                }
            }
        }
    }

    private var statusBar: some View {
        HStack(spacing: 10) {
            if viewModel.isStudyStreaming {
                ProgressView()
                    .controlSize(.small)
            } else {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            }

            Text(statusText)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(2)

            Spacer()
        }
        .padding(.horizontal)
        .padding(.vertical, 10)
        .background(Color.listenerBackground)
    }

    private var messagesView: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 12) {
                    ForEach(viewModel.studyMessages) { message in
                        StudyMessageBubble(message: message)
                    }

                    Color.clear
                        .frame(height: 1)
                        .id(bottomID)
                }
                .padding()
            }
            .onAppear {
                scrollToBottom(proxy)
            }
            .onChange(of: viewModel.studyMessages) { _, _ in
                scrollToBottom(proxy)
            }
            .onChange(of: viewModel.studyStatusText) { _, _ in
                scrollToBottom(proxy)
            }
        }
    }

    private var composer: some View {
        HStack(alignment: .bottom, spacing: 10) {
            TextField("Ask a follow-up", text: $followUpText, axis: .vertical)
                .textFieldStyle(.plain)
                .lineLimit(1...4)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(Color.listenerSecondaryGroupedBackground, in: RoundedRectangle(cornerRadius: 8))
                .overlay {
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(Color.listenerSeparator, lineWidth: 0.5)
                }
                .submitLabel(.send)
                .onSubmit(sendFollowUp)

            Button(action: sendFollowUp) {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(canSendFollowUp ? Color.accentColor : Color.secondary)
                    .frame(width: 34, height: 34)
            }
            .buttonStyle(.plain)
            .disabled(!canSendFollowUp)
            .accessibilityLabel("Send follow-up")
        }
        .padding()
        .background(Color.listenerBackground)
    }

    private var statusText: String {
        if !viewModel.studyStatusText.isEmpty {
            return viewModel.studyStatusText
        }
        return viewModel.isStudyStreaming ? "Starting study session..." : "Ready"
    }

    private var canSendFollowUp: Bool {
        !followUpText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !viewModel.isStudyStreaming
    }

    private func sendFollowUp() {
        let text = followUpText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !viewModel.isStudyStreaming else { return }
        followUpText = ""
        viewModel.sendStudyFollowUp(text)
    }

    private func scrollToBottom(_ proxy: ScrollViewProxy) {
        DispatchQueue.main.async {
            proxy.scrollTo(bottomID, anchor: .bottom)
        }
    }
}

private struct StudyMessageBubble: View {
    @EnvironmentObject private var viewModel: ListenerViewModel

    let message: StudyChatMessage

    var body: some View {
        HStack(alignment: .bottom) {
            if message.role == .user {
                Spacer(minLength: 44)
            }

            VStack(alignment: .leading, spacing: 7) {
                Text(message.role.label)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                if message.text.isEmpty, message.isStreaming {
                    HStack(spacing: 8) {
                        ProgressView()
                            .controlSize(.small)
                        Text("Waiting for the first words...")
                            .foregroundStyle(.secondary)
                    }
                    .font(.body)
                } else {
                    StudyMarkdownText(text: message.text)
                }
            }
            .padding(12)
            .frame(maxWidth: 720, alignment: .leading)
            .background(messageBackground, in: RoundedRectangle(cornerRadius: 8))
            .overlay {
                RoundedRectangle(cornerRadius: 8)
                    .stroke(Color.listenerSeparator.opacity(message.role == .user ? 0 : 1), lineWidth: 0.5)
            }
            .contextMenu {
                Button {
                    copyStudyTextToPasteboard(message.text)
                } label: {
                    Label("Copy", systemImage: "doc.on.doc")
                }
                .disabled(message.text.isEmpty)

                Button {
                    viewModel.speak(message.text)
                } label: {
                    Label("Speak", systemImage: "speaker.wave.2")
                }
                .disabled(message.text.isEmpty)
            }

            if message.role == .assistant {
                Spacer(minLength: 44)
            }
        }
    }

    private var messageBackground: Color {
        switch message.role {
        case .user:
            Color.accentColor.opacity(0.14)
        case .assistant:
            Color.listenerSecondaryGroupedBackground
        }
    }
}

private struct StudyMarkdownText: View {
    let text: String

    var body: some View {
        Text(markdownText)
            .font(.body)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var markdownText: AttributedString {
        let displayText = text.isEmpty ? " " : text
        if let parsed = try? AttributedString(
            markdown: displayText,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        ) {
            return parsed
        }
        return AttributedString(displayText)
    }
}

private extension View {
    @ViewBuilder
    func listenerInlineNavigationTitle() -> some View {
        #if os(macOS) && !targetEnvironment(macCatalyst)
        self
        #else
        navigationBarTitleDisplayMode(.inline)
        #endif
    }
}

private extension ToolbarItemPlacement {
    static var listenerTrailingToolbar: ToolbarItemPlacement {
        #if os(macOS) && !targetEnvironment(macCatalyst)
        .automatic
        #else
        .topBarTrailing
        #endif
    }
}

private func copyStudyTextToPasteboard(_ text: String) {
    #if canImport(UIKit)
    UIPasteboard.general.string = text
    #elseif canImport(AppKit)
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
    #endif
}
