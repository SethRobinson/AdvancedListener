import SwiftUI

#if canImport(UIKit)
import UIKit

struct SelectableTranscriptText: UIViewRepresentable {
    let text: String
    let fontSize: CGFloat
    var isTextSelectionEnabled = true
    let onSpeak: (String) -> Void
    let onStudy: (String) -> Void

    func makeUIView(context: Context) -> ActionTextView {
        let textView = ActionTextView()
        textView.isEditable = false
        textView.isSelectable = true
        textView.isScrollEnabled = false
        textView.backgroundColor = .clear
        textView.textContainerInset = .zero
        textView.textContainer.lineFragmentPadding = 0
        textView.font = .systemFont(ofSize: fontSize)
        textView.adjustsFontForContentSizeCategory = false
        textView.onSpeak = onSpeak
        textView.onStudy = onStudy
        textView.delegate = textView
        textView.setTextSelectionEnabled(isTextSelectionEnabled)
        return textView
    }

    func updateUIView(_ uiView: ActionTextView, context: Context) {
        if uiView.text != text {
            uiView.text = text
        }
        uiView.font = .systemFont(ofSize: fontSize)
        uiView.onSpeak = onSpeak
        uiView.onStudy = onStudy
        uiView.setTextSelectionEnabled(isTextSelectionEnabled)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: ActionTextView, context: Context) -> CGSize? {
        let width = proposal.width ?? 300
        let size = uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        return CGSize(width: width, height: size.height)
    }
}

final class ActionTextView: UITextView, UITextViewDelegate {
    var onSpeak: ((String) -> Void)?
    var onStudy: ((String) -> Void)?

    func setTextSelectionEnabled(_ isEnabled: Bool) {
        isSelectable = isEnabled
        isUserInteractionEnabled = isEnabled
        if !isEnabled {
            clearSelection()
        }
    }

    func textView(
        _ textView: UITextView,
        editMenuForTextIn range: NSRange,
        suggestedActions: [UIMenuElement]
    ) -> UIMenu? {
        guard range.length > 0 else {
            return UIMenu(children: suggestedActions)
        }

        let speakAction = UIAction(title: "Speak", image: UIImage(systemName: "speaker.wave.2")) { [weak self] _ in
            self?.speakSelection(in: range)
        }

        let studyAction = UIAction(title: "Study", image: UIImage(systemName: "book")) { [weak self] _ in
            self?.studySelection(in: range)
        }

        return UIMenu(children: suggestedActions + [speakAction, studyAction])
    }

    private func speakSelection(in range: NSRange? = nil) {
        let textToSpeak = selectedText(in: range) ?? text ?? ""
        clearSelection()
        onSpeak?(textToSpeak)
    }

    private func studySelection(in range: NSRange? = nil) {
        let textToStudy = selectedText(in: range) ?? text ?? ""
        clearSelection()
        onStudy?(textToStudy)
    }

    private func selectedText(in range: NSRange? = nil) -> String? {
        let range = range ?? selectedRange
        guard range.length > 0,
              let swiftRange = Range(range, in: text)
        else {
            return nil
        }
        return String(text[swiftRange])
    }

    private func clearSelection() {
        selectedRange = NSRange(location: 0, length: 0)
        resignFirstResponder()
    }
}

#elseif canImport(AppKit)
import AppKit

struct SelectableTranscriptText: NSViewRepresentable {
    let text: String
    let fontSize: CGFloat
    var isTextSelectionEnabled = true
    let onSpeak: (String) -> Void
    let onStudy: (String) -> Void

    func makeNSView(context: Context) -> ActionTextView {
        let textView = ActionTextView()
        textView.isEditable = false
        textView.isSelectable = true
        textView.drawsBackground = false
        textView.textContainerInset = .zero
        textView.textContainer?.lineFragmentPadding = 0
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.heightTracksTextView = false
        textView.isHorizontallyResizable = false
        textView.isVerticallyResizable = true
        textView.autoresizingMask = [.width]
        textView.font = .systemFont(ofSize: fontSize)
        textView.textColor = .labelColor
        textView.onSpeak = onSpeak
        textView.onStudy = onStudy
        textView.setTextSelectionEnabled(isTextSelectionEnabled)
        return textView
    }

    func updateNSView(_ nsView: ActionTextView, context: Context) {
        if nsView.string != text {
            nsView.string = text
        }
        nsView.font = .systemFont(ofSize: fontSize)
        nsView.onSpeak = onSpeak
        nsView.onStudy = onStudy
        nsView.setTextSelectionEnabled(isTextSelectionEnabled)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: ActionTextView, context: Context) -> CGSize? {
        let width = proposal.width ?? 300
        nsView.textContainer?.containerSize = CGSize(width: width, height: .greatestFiniteMagnitude)
        nsView.textContainer?.widthTracksTextView = true

        if let layoutManager = nsView.layoutManager,
           let textContainer = nsView.textContainer {
            layoutManager.ensureLayout(for: textContainer)
            let usedRect = layoutManager.usedRect(for: textContainer)
            let height = ceil(usedRect.height + nsView.textContainerInset.height * 2)
            return CGSize(width: width, height: max(height, nsView.font?.pointSize ?? 17))
        }

        return CGSize(width: width, height: 24)
    }
}

final class ActionTextView: NSTextView {
    var onSpeak: ((String) -> Void)?
    var onStudy: ((String) -> Void)?

    func setTextSelectionEnabled(_ isEnabled: Bool) {
        isSelectable = isEnabled
        if !isEnabled {
            clearSelection()
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = super.menu(for: event) ?? NSMenu()
        guard selectedText?.isEmpty == false else {
            return menu
        }

        if !menu.items.isEmpty {
            menu.addItem(.separator())
        }

        let speakItem = NSMenuItem(title: "Speak", action: #selector(speakSelection(_:)), keyEquivalent: "")
        speakItem.target = self
        menu.addItem(speakItem)

        let studyItem = NSMenuItem(title: "Study", action: #selector(studySelection(_:)), keyEquivalent: "")
        studyItem.target = self
        menu.addItem(studyItem)
        return menu
    }

    @objc private func speakSelection(_ sender: Any?) {
        let textToSpeak = selectedText ?? string
        clearSelection()
        onSpeak?(textToSpeak)
    }

    @objc private func studySelection(_ sender: Any?) {
        let textToStudy = selectedText ?? string
        clearSelection()
        onStudy?(textToStudy)
    }

    private var selectedText: String? {
        let range = selectedRange()
        guard range.length > 0,
              let swiftRange = Range(range, in: string)
        else {
            return nil
        }
        return String(string[swiftRange])
    }

    private func clearSelection() {
        setSelectedRange(NSRange(location: 0, length: 0))
        window?.makeFirstResponder(nil)
    }
}
#endif
