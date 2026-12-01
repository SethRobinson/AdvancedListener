import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

struct MainView: View {
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var viewModel: ListenerViewModel

    var body: some View {
        NavigationStack {
            Group {
                if viewModel.hasAPIKey {
                    listenerContent
                } else {
                    APIKeyView()
                }
            }
            .navigationTitle("Advanced Listener")
            .listenerNavigationBarHidden(viewModel.hasAPIKey)
            .sheet(isPresented: $viewModel.isShowingSettings) {
                SettingsView()
            }
            .sheet(isPresented: $viewModel.isShowingAbout) {
                AboutView()
            }
            .listenerFullScreenModal(isPresented: $viewModel.isShowingConversationLogs) {
                ConversationLogsView()
            }
            .sheet(isPresented: $viewModel.isShowingLog) {
                DiagnosticLogView()
            }
            .listenerFullScreenModal(isPresented: rootStudyPresentationBinding) {
                StudyView()
            }
            .alert(item: $viewModel.seriousError) { error in
                Alert(
                    title: Text("Serious Listener Error"),
                    message: Text(error.message),
                    primaryButton: .default(Text("System Logs")) {
                        viewModel.dismissSeriousError()
                        viewModel.showSystemLogs()
                    },
                    secondaryButton: .cancel(Text("Dismiss")) {
                        viewModel.dismissSeriousError()
                    }
                )
            }
        }
        .onChange(of: scenePhase) { _, newPhase in
            viewModel.handleScenePhase(isForeground: newPhase == .active)
        }
    }

    private var rootStudyPresentationBinding: Binding<Bool> {
        Binding(
            get: {
                viewModel.isShowingStudy && !viewModel.isShowingConversationLogs
            },
            set: { isPresented in
                if !isPresented {
                    viewModel.closeStudy()
                }
            }
        )
    }

    private var listenerContent: some View {
        GeometryReader { geometry in
            let usesCompactControls = geometry.size.width < 500

            Group {
                switch settings.conversationMode {
                case .standard:
                    standardListenerContent(usesCompactControls: usesCompactControls)
                case .twoPerson:
                    twoPersonListenerContent(usesCompactControls: usesCompactControls)
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .background(Color.listenerGroupedBackground)
    }

    private func standardListenerContent(usesCompactControls: Bool) -> some View {
        VStack(spacing: 0) {
            topBar(usesCompactControls: usesCompactControls)
            Divider()
            transcriptList
            if !viewModel.connectionState.isActive {
                Divider()
                phraseControls
            }
        }
    }

    private func twoPersonListenerContent(usesCompactControls: Bool) -> some View {
        VStack(spacing: 0) {
            ConversationPane(
                side: .targetSpeaker,
                direction: settings.targetSpeakerPhraseDirection,
                isFlipped: true
            )
            .frame(maxHeight: .infinity)

            Divider()
            twoPersonCenterBar(usesCompactControls: usesCompactControls)
            Divider()

            ConversationPane(
                side: .sourceSpeaker,
                direction: settings.sourceSpeakerPhraseDirection,
                isFlipped: false
            )
            .frame(maxHeight: .infinity)
        }
    }

    private func topBar(usesCompactControls: Bool) -> some View {
        VStack(spacing: usesCompactControls ? 6 : 10) {
            modeControls(usesCompactControls: usesCompactControls)
            languageControls

            listenControl(usesCompactControls: usesCompactControls)
        }
        .padding(.horizontal, usesCompactControls ? 10 : 16)
        .padding(.top, usesCompactControls ? 5 : 8)
        .padding(.bottom, usesCompactControls ? 6 : 10)
        .background(Color.listenerBackground)
    }

    private func twoPersonCenterBar(usesCompactControls: Bool) -> some View {
        VStack(spacing: usesCompactControls ? 6 : 10) {
            modeControls(usesCompactControls: usesCompactControls)
            languageControls
            listenControl(usesCompactControls: usesCompactControls)
        }
        .padding(.horizontal, usesCompactControls ? 10 : 16)
        .padding(.vertical, usesCompactControls ? 6 : 10)
        .background(Color.listenerBackground)
    }

    private func modeControls(usesCompactControls: Bool) -> some View {
        HStack {
            modeToggle(usesCompactControls: usesCompactControls)
            SpokenTranslationMenu(
                viewModel: viewModel,
                output: viewModel.liveSpeechOutput,
                isListening: viewModel.connectionState.isActive,
                isMuted: viewModel.interpreterMuted,
                source: settings.sourceLanguage,
                target: settings.targetLanguage
            )
        }
    }

    private func modeToggle(usesCompactControls: Bool) -> some View {
        Picker("View", selection: conversationModeBinding) {
            ForEach(ConversationMode.allCases) { mode in
                Text(mode.title).tag(mode)
            }
        }
        .pickerStyle(.segmented)
        .controlSize(usesCompactControls ? .small : .regular)
        .frame(height: usesCompactControls ? 30 : nil)
        .disabled(viewModel.isPhraseRecording)
    }

    private var languageControls: some View {
        HStack(spacing: 8) {
            languageDirectionRow
            listenerActionControls
        }
    }

    private var languageDirectionRow: some View {
        HStack(spacing: 6) {
            LanguagePicker(
                title: settings.conversationMode == .standard ? "Language A" : "Source",
                selection: sourceLanguageBinding
            )
            languageSwapButton
            LanguagePicker(
                title: settings.conversationMode == .standard ? "Language B" : "Target",
                selection: targetLanguageBinding
            )
        }
        .disabled(viewModel.isPhraseRecording)
        .layoutPriority(1)
    }

    private var languageSwapButton: some View {
        Button {
            viewModel.swapLanguages()
        } label: {
            actionIcon("arrow.left.arrow.right", size: 18, frame: 38)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Swap languages")
    }

    private var listenerActionControls: some View {
        VStack(spacing: 4) {
            optionsMenu
            clearTranscriptButton
        }
        .frame(width: 44)
    }

    private var clearTranscriptButton: some View {
        Button {
            viewModel.clearTranscript()
        } label: {
            actionIcon("trash")
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Clear transcript")
    }

    private var optionsMenu: some View {
        Menu {
            Button {
                performAfterMenuDismiss {
                    viewModel.showConversationLogs()
                }
            } label: {
                Label("View Logs", systemImage: "calendar.badge.clock")
            }

            Button {
                performAfterMenuDismiss {
                    viewModel.isShowingSettings = true
                }
            } label: {
                Label("Settings", systemImage: "gearshape")
            }

            Button {
                performAfterMenuDismiss {
                    viewModel.isShowingAbout = true
                }
            } label: {
                Label("About", systemImage: "info.circle")
            }
        } label: {
            actionIcon("ellipsis.circle")
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Options")
    }

    private func performAfterMenuDismiss(_ action: @escaping @MainActor () -> Void) {
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 120_000_000)
            action()
        }
    }

    private func actionIcon(_ systemName: String, size: CGFloat = 17, frame: CGFloat = 34) -> some View {
        Image(systemName: systemName)
            .font(.system(size: size, weight: .semibold))
            .foregroundStyle(Color.accentColor)
            .frame(width: frame, height: frame)
            .background(Color.listenerSecondaryGroupedBackground, in: RoundedRectangle(cornerRadius: 8))
            .overlay {
                RoundedRectangle(cornerRadius: 8)
                    .stroke(Color.listenerSeparator, lineWidth: 0.5)
            }
            .frame(width: max(44, frame), height: max(44, frame))
            .contentShape(Rectangle())
    }

    private func listenControl(usesCompactControls: Bool) -> some View {
        HStack(spacing: usesCompactControls ? 8 : 12) {
            Button {
                if viewModel.connectionState.isActive {
                    viewModel.stopListening()
                } else {
                    viewModel.startListening()
                }
            } label: {
                Label(
                    viewModel.connectionState.isActive ? "Stop Listening" : "Start Listening",
                    systemImage: viewModel.connectionState.isActive ? "stop.circle.fill" : "waveform.circle.fill"
                )
                .font(usesCompactControls ? .system(size: max(15, settings.transcriptFontSize * 0.82), weight: .semibold) : .body)
                .lineLimit(1)
                .minimumScaleFactor(0.78)
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(usesCompactControls ? .regular : .large)

            Text(connectionTitle(viewModel.connectionState))
                .font(usesCompactControls ? .system(size: max(13, settings.transcriptFontSize * 0.72), weight: .medium) : .callout)
                .foregroundStyle(viewModel.connectionState.isActive ? .green : .secondary)
                .lineLimit(usesCompactControls ? 1 : 2)
                .minimumScaleFactor(0.78)
                .frame(width: usesCompactControls ? 122 : 150, alignment: .leading)
        }
    }

    private var conversationModeBinding: Binding<ConversationMode> {
        Binding(
            get: { settings.conversationMode },
            set: { viewModel.setConversationMode($0) }
        )
    }

    private var sourceLanguageBinding: Binding<String> {
        Binding(
            get: { settings.sourceLanguageID },
            set: { viewModel.setSourceLanguage($0) }
        )
    }

    private var targetLanguageBinding: Binding<String> {
        Binding(
            get: { settings.targetLanguageID },
            set: { viewModel.setTargetLanguage($0) }
        )
    }

    private var transcriptList: some View {
        TranscriptLaneBoard(
            side: .sourceSpeaker,
            sourceLanguage: settings.sourceLanguage,
            translationLanguage: settings.targetLanguage
        )
    }

    private var phraseControls: some View {
        VStack(spacing: 8) {
            Text("Hold to translate and speak")
                .font(.system(size: settings.transcriptFontSize * 0.76, weight: .semibold))
                .foregroundStyle(.secondary)

            HStack(spacing: 10) {
                ForEach(standardPhraseDirections) { direction in
                    HoldPhraseButton(direction: direction, style: .standard)
                }
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 10)
        .background(Color.listenerBackground)
    }

    private var standardPhraseDirections: [PhraseDirection] {
        [
            settings.sourceSpeakerPhraseDirection,
            settings.targetSpeakerPhraseDirection
        ]
    }
}

private struct APIKeyView: View {
    @EnvironmentObject private var viewModel: ListenerViewModel

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "key.viewfinder")
                .font(.system(size: 54))
                .foregroundStyle(.tint)

            Text("OpenAI API Key")
                .font(.title.bold())

            Text("Your key is stored locally in Keychain and used directly from this device.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)

            SecureField("sk-...", text: $viewModel.apiKeyDraft)
                .textContentType(.password)
                .listenerTextInputPlain()
                .autocorrectionDisabled()
                .padding()
                .background(Color.listenerSecondaryGroupedBackground, in: RoundedRectangle(cornerRadius: 8))
                .frame(maxWidth: 520)

            Button {
                viewModel.saveAPIKey()
            } label: {
                Label("Save Key", systemImage: "checkmark.circle.fill")
                    .frame(maxWidth: 260)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(viewModel.apiKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.listenerGroupedBackground)
    }
}

private struct TranscriptLaneBoard: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var viewModel: ListenerViewModel
    let side: ConversationSide
    let sourceLanguage: LanguageOption
    let translationLanguage: LanguageOption
    @State private var dragSnapshot: SplitDragSnapshot?
    @State private var dragRatio: Double?

    var body: some View {
        GeometryReader { geometry in
            let usesStackedLanes = geometry.size.width < 500 || (geometry.size.width < 620 && geometry.size.height > geometry.size.width)
            let available = max(1, usesStackedLanes ? geometry.size.height : geometry.size.width)
            let dividerLength: CGFloat = 12
            let contentLength = max(1, available - dividerLength)
            let ratio = displayedRatio(for: contentLength)
            let firstLength = contentLength * CGFloat(ratio)
            let secondLength = contentLength - firstLength

            Group {
                if usesStackedLanes {
                    VStack(spacing: 0) {
                        lane(.source, language: sourceLanguage)
                            .frame(height: firstLength)
                        divider(axis: .vertical, contentLength: contentLength)
                        lane(.translation, language: translationLanguage)
                            .frame(height: secondLength)
                    }
                } else {
                    HStack(spacing: 0) {
                        lane(.source, language: sourceLanguage)
                            .frame(width: firstLength)
                        divider(axis: .horizontal, contentLength: contentLength)
                        lane(.translation, language: translationLanguage)
                            .frame(width: secondLength)
                    }
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .coordinateSpace(name: splitCoordinateSpaceName)
            .transaction { transaction in
                if dragSnapshot != nil {
                    transaction.animation = nil
                }
            }
        }
    }

    @ViewBuilder
    private func lane(_ laneKind: TranscriptLaneKind, language: LanguageOption) -> some View {
        TranscriptLaneView(
            side: side,
            laneKind: laneKind,
            language: language
        )
    }

    private enum DividerAxis: Equatable {
        case horizontal
        case vertical
    }

    private struct SplitDragSnapshot {
        let ratio: Double
        let contentLength: CGFloat
        let startLocation: CGFloat
    }

    private func divider(axis: DividerAxis, contentLength: CGFloat) -> some View {
        ZStack {
            Color.listenerGroupedBackground
            Capsule()
                .fill(Color.listenerSeparator)
                .frame(
                    width: axis == .horizontal ? 3 : 46,
                    height: axis == .horizontal ? 46 : 3
                )
        }
        .frame(
            width: axis == .horizontal ? 12 : nil,
            height: axis == .vertical ? 12 : nil
        )
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .named(splitCoordinateSpaceName))
                .onChanged { value in
                    updateDragRatio(with: value, axis: axis, contentLength: contentLength)
                }
                .onEnded { value in
                    let finalRatio = updateDragRatio(with: value, axis: axis, contentLength: contentLength)
                    viewModel.settings.setTranscriptLaneSplitRatio(finalRatio, for: side)
                    clearDragPreview()
                }
        )
        .accessibilityLabel("Transcript lane divider")
    }

    private var splitCoordinateSpaceName: String {
        "transcript-lane-board-\(side.rawValue)"
    }

    @discardableResult
    private func updateDragRatio(with value: DragGesture.Value, axis: DividerAxis, contentLength: CGFloat) -> Double {
        let snapshot = dragSnapshot ?? SplitDragSnapshot(
            ratio: displayedRatio(for: contentLength),
            contentLength: contentLength,
            startLocation: location(of: value.startLocation, axis: axis)
        )

        let delta = location(of: value.location, axis: axis) - snapshot.startLocation
        let startLength = CGFloat(snapshot.ratio) * snapshot.contentLength
        let nextRatio = Double((startLength + delta) / snapshot.contentLength)
        let clampedNextRatio = clampedRatio(nextRatio, contentLength: snapshot.contentLength)
        var transaction = Transaction()
        transaction.disablesAnimations = true
        transaction.animation = nil
        withTransaction(transaction) {
            dragSnapshot = snapshot
            dragRatio = clampedNextRatio
        }
        return clampedNextRatio
    }

    private func clearDragPreview() {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        transaction.animation = nil
        withTransaction(transaction) {
            dragSnapshot = nil
            dragRatio = nil
        }
    }

    private func location(of point: CGPoint, axis: DividerAxis) -> CGFloat {
        axis == .horizontal ? point.x : point.y
    }

    private func displayedRatio(for contentLength: CGFloat) -> Double {
        clampedRatio(dragRatio ?? settings.transcriptLaneSplitRatio(for: side), contentLength: contentLength)
    }

    private func clampedRatio(for contentLength: CGFloat) -> Double {
        clampedRatio(settings.transcriptLaneSplitRatio(for: side), contentLength: contentLength)
    }

    private func clampedRatio(_ ratio: Double, contentLength: CGFloat) -> Double {
        let minimumVisibleLength = min(CGFloat(42), max(1, contentLength * 0.45))
        let minimumRatio = Double(minimumVisibleLength / max(1, contentLength))
        return min(max(ratio, minimumRatio), 1 - minimumRatio)
    }
}

private struct TranscriptLaneView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var viewModel: ListenerViewModel
    let side: ConversationSide
    let laneKind: TranscriptLaneKind
    let language: LanguageOption
    @State private var shouldAutoScroll = true
    @State private var isDraggingScroll = false
    @State private var isBottomVisible = true
    @State private var bottomY: CGFloat = 0
    @State private var viewportHeight: CGFloat = 0

    private static let bottomVisibilityTolerance: CGFloat = 44

    var body: some View {
        GeometryReader { geometry in
            let usesCompactEmptyState = geometry.size.height < 220 || geometry.size.width < 260
            content(usesCompactEmptyState: usesCompactEmptyState)
                .frame(width: geometry.size.width, height: geometry.size.height)
        }
    }

    private func content(usesCompactEmptyState: Bool) -> some View {
        let entries = viewModel.entries(for: side, laneKind: laneKind)
        let previews = viewModel.phrasePreviewEntries(for: side, laneKind: laneKind)
        let bottomID = "transcript-bottom-\(side.rawValue)-\(laneKind.rawValue)"

        return VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(displayedLaneTitle)
                    .font(.system(size: settings.transcriptFontSize * 0.72, weight: .semibold))
                    .foregroundStyle(laneKind == .source ? .blue : .green)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
                Text(displayedLanguageTitle)
                    .font(.system(size: settings.transcriptFontSize * 0.66, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color.listenerBackground)

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 10) {
                        if entries.isEmpty && previews.isEmpty {
                            transcriptEmptyState(usesCompactLayout: usesCompactEmptyState)
                        }

                        ForEach(entries) { entry in
                            TranscriptEntryCard(entry: entry)
                                .id(entry.id)
                        }

                        ForEach(previews) { entry in
                            TranscriptEntryCard(
                                entry: entry,
                                isRecordingPreview: viewModel.isPhraseRecording
                            )
                            .id(entry.id)
                        }

                        Color.clear
                            .frame(height: 12)
                            .id(bottomID)
                            .background {
                                GeometryReader { geometry in
                                    Color.clear.preference(
                                        key: TranscriptBottomYPreferenceKey.self,
                                        value: geometry.frame(in: .named(scrollCoordinateSpace)).maxY
                                    )
                                }
                            }
                    }
                    .padding(10)
                }
                .onChange(of: viewModel.transcriptRevision) { _, _ in
                    guard shouldAutoScroll else { return }
                    scheduleScroll(proxy, bottomID: bottomID)
                }
                .onAppear {
                    scheduleScroll(proxy, bottomID: bottomID)
                }
                .coordinateSpace(name: scrollCoordinateSpace)
                .background {
                    GeometryReader { geometry in
                        Color.clear.preference(
                            key: TranscriptViewportHeightPreferenceKey.self,
                            value: geometry.size.height
                        )
                    }
                }
                .simultaneousGesture(
                    DragGesture(minimumDistance: 8)
                        .onChanged { _ in
                            isDraggingScroll = true
                            shouldAutoScroll = false
                        }
                        .onEnded { _ in
                            isDraggingScroll = false
                            shouldAutoScroll = isBottomVisible
                        }
                )
                .onPreferenceChange(TranscriptBottomYPreferenceKey.self) { value in
                    bottomY = value
                    updateAutoScrollState()
                }
                .onPreferenceChange(TranscriptViewportHeightPreferenceKey.self) { value in
                    viewportHeight = value
                    updateAutoScrollState()
                }
            }
        }
        .background(Color.listenerGroupedBackground)
    }

    @ViewBuilder
    private func transcriptEmptyState(usesCompactLayout: Bool) -> some View {
        if usesCompactLayout {
            CompactTranscriptEmptyState(
                title: displayedLaneTitle,
                systemImage: laneKind == .source ? "text.quote" : "translate",
                status: connectionTitle(viewModel.connectionState(for: side))
            )
        } else {
            ContentUnavailableView(
                displayedLaneTitle,
                systemImage: laneKind == .source ? "text.quote" : "translate",
                description: Text(connectionTitle(viewModel.connectionState(for: side)))
            )
            .padding(.top, 48)
        }
    }

    private var scrollCoordinateSpace: String {
        "transcript-scroll-\(side.rawValue)-\(laneKind.rawValue)"
    }

    private var displayedLaneTitle: String {
        if settings.conversationMode == .standard, laneKind == .source {
            return "Heard"
        }
        return laneKind.title
    }

    private var displayedLanguageTitle: String {
        guard settings.conversationMode == .standard else { return language.displayName }
        return "\(settings.sourceLanguage.flag) \(settings.sourceLanguage.name) ↔ \(settings.targetLanguage.flag) \(settings.targetLanguage.name)"
    }

    private func scheduleScroll(_ proxy: ScrollViewProxy, bottomID: String) {
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 40_000_000)
            guard !Task.isCancelled, shouldAutoScroll else { return }
            withAnimation(.easeOut(duration: 0.16)) {
                proxy.scrollTo(bottomID, anchor: .bottom)
            }
        }
    }

    private func updateAutoScrollState() {
        guard viewportHeight > 0 else { return }

        let bottomIsVisible = bottomY <= viewportHeight + Self.bottomVisibilityTolerance
        isBottomVisible = bottomIsVisible

        if bottomIsVisible {
            shouldAutoScroll = true
        } else if isDraggingScroll {
            shouldAutoScroll = false
        }
    }
}

private struct TranscriptBottomYPreferenceKey: PreferenceKey {
    static let defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

private struct TranscriptViewportHeightPreferenceKey: PreferenceKey {
    static let defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

private struct CompactTranscriptEmptyState: View {
    @EnvironmentObject private var settings: AppSettings
    let title: String
    let systemImage: String
    let status: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: systemImage)
                .font(.system(size: min(max(15, settings.transcriptFontSize * 0.72), 20), weight: .semibold))
                .foregroundStyle(Color.secondary.opacity(0.72))

            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: min(max(12, settings.transcriptFontSize * 0.62), 16), weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)

                Text(status)
                    .font(.system(size: min(max(11, settings.transcriptFontSize * 0.54), 14), weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
        .multilineTextAlignment(.leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .center)
    }
}

private struct ConversationPane: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var viewModel: ListenerViewModel
    let side: ConversationSide
    let direction: PhraseDirection
    let isFlipped: Bool

    var body: some View {
        GeometryReader { geometry in
            let usesCompactPaneLayout = geometry.size.width < 500

            VStack(spacing: 0) {
                HStack(spacing: usesCompactPaneLayout ? 6 : 8) {
                    Text(direction.target.flag)
                        .font(.system(size: max(22, settings.transcriptFontSize * (usesCompactPaneLayout ? 1.18 : 1.35))))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(direction.target.name)
                            .font(.system(size: settings.transcriptFontSize * (usesCompactPaneLayout ? 0.82 : 0.88), weight: .semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.78)
                        Text(conversationPaneStatusTitle(viewModel.connectionState(for: side), language: liveSourceLanguage))
                            .font(.system(size: settings.transcriptFontSize * (usesCompactPaneLayout ? 0.62 : 0.66)))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .layoutPriority(1)
                    Spacer(minLength: 0)
                    WaveformView(
                        level: viewModel.inputAudioLevel,
                        isActive: viewModel.connectionState(for: side).isActive || viewModel.isPhraseRecording,
                        barCount: usesCompactPaneLayout ? 10 : 14,
                        barWidth: usesCompactPaneLayout ? 3 : 4,
                        barSpacing: usesCompactPaneLayout ? 2 : 3,
                        minimumBarHeight: usesCompactPaneLayout ? 6 : 8,
                        heightScale: usesCompactPaneLayout ? 24 : 34
                    )
                        .frame(width: usesCompactPaneLayout ? 46 : 64, height: 24)
                }
                .padding(.horizontal, usesCompactPaneLayout ? 12 : 16)
                .padding(.vertical, usesCompactPaneLayout ? 6 : 8)
                .background(Color.listenerBackground)

                HStack(spacing: 0) {
                    TranscriptLaneBoard(
                        side: side,
                        sourceLanguage: liveSourceLanguage,
                        translationLanguage: liveTranslationLanguage
                    )
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .layoutPriority(1)

                    if !viewModel.connectionState.isActive {
                        Divider()
                        ConversationHoldRail(direction: direction, usesCompactLayout: usesCompactPaneLayout)
                    }
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .rotationEffect(.degrees(isFlipped ? 180 : 0))
        .background(Color.listenerGroupedBackground)
    }

    private var liveSourceLanguage: LanguageOption {
        side == .sourceSpeaker ? settings.sourceLanguage : settings.targetLanguage
    }

    private var liveTranslationLanguage: LanguageOption {
        side == .sourceSpeaker ? settings.targetLanguage : settings.sourceLanguage
    }
}

private struct ConversationHoldRail: View {
    @EnvironmentObject private var settings: AppSettings
    let direction: PhraseDirection
    let usesCompactLayout: Bool

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 8)

            HoldPhraseButton(direction: direction, style: usesCompactLayout ? .compactRail : .rail)

            Spacer(minLength: 8)
        }
        .frame(width: railWidth)
        .frame(maxHeight: .infinity)
        .padding(.vertical, 8)
        .background(Color.listenerBackground)
    }

    private var railWidth: CGFloat {
        if usesCompactLayout {
            return CGFloat(min(max(64, settings.transcriptFontSize * 2.4), 72))
        }

        return CGFloat(min(max(72, settings.transcriptFontSize * 4.2), 88))
    }
}

struct DiagnosticLogView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var viewModel: ListenerViewModel

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(viewModel.diagnosticLogText.isEmpty ? "No diagnostic events yet." : viewModel.diagnosticLogText)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
            }
            .navigationTitle("System Logs")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        viewModel.refreshDiagnosticLog()
                    } label: {
                        Label("Refresh", systemImage: "arrow.clockwise")
                    }
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
            .onAppear {
                viewModel.refreshDiagnosticLog()
            }
        }
    }
}

private struct LanguagePicker: View {
    let title: String
    @Binding var selection: String

    var body: some View {
        Menu {
            ForEach(LanguageOption.supported) { language in
                Button {
                    selection = language.id
                } label: {
                    if language.id == selection {
                        Label(language.displayName, systemImage: "checkmark")
                    } else {
                        Text(language.displayName)
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(selectedLanguage.flag)
                    .font(.system(size: 17))
                Text(selectedLanguage.name)
                    .font(.system(size: 17, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.62)
                Spacer(minLength: 2)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
            }
            .foregroundStyle(Color.accentColor)
            .frame(minWidth: 90, maxWidth: .infinity, minHeight: 42)
            .padding(.leading, 8)
            .padding(.trailing, 6)
            .background(Color.listenerSecondaryGroupedBackground, in: RoundedRectangle(cornerRadius: 8))
            .overlay {
                RoundedRectangle(cornerRadius: 8)
                    .stroke(Color.listenerSeparator, lineWidth: 0.5)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }

    private var selectedLanguage: LanguageOption {
        LanguageOption.option(for: selection)
    }
}

private enum HoldPhraseButtonStyle {
    case standard
    case rail
    case compactRail

    var circleSize: CGFloat {
        switch self {
        case .standard:
            38
        case .rail:
            40
        case .compactRail:
            34
        }
    }

    var iconSize: CGFloat {
        switch self {
        case .standard:
            21
        case .rail:
            22
        case .compactRail:
            20
        }
    }

    var spacing: CGFloat {
        switch self {
        case .standard:
            7
        case .rail:
            6
        case .compactRail:
            5
        }
    }

    var waveformHeight: CGFloat {
        switch self {
        case .standard:
            18
        case .rail:
            16
        case .compactRail:
            14
        }
    }

    var minHeight: CGFloat {
        switch self {
        case .standard:
            84
        case .rail:
            108
        case .compactRail:
            96
        }
    }

    var horizontalPadding: CGFloat {
        switch self {
        case .standard:
            10
        case .rail:
            8
        case .compactRail:
            6
        }
    }

    var verticalPadding: CGFloat {
        switch self {
        case .standard:
            8
        case .rail:
            10
        case .compactRail:
            8
        }
    }

    var fixedWidth: CGFloat? {
        switch self {
        case .standard:
            nil
        case .rail:
            60
        case .compactRail:
            52
        }
    }

    var maxWidth: CGFloat? {
        switch self {
        case .standard:
            .infinity
        case .rail, .compactRail:
            nil
        }
    }

    var titleScale: Double {
        switch self {
        case .standard:
            0.86
        case .rail:
            0.74
        case .compactRail:
            0.7
        }
    }

    var waveformBarCount: Int {
        switch self {
        case .standard:
            10
        case .rail:
            7
        case .compactRail:
            6
        }
    }

    var waveformBarWidth: CGFloat {
        switch self {
        case .standard:
            3
        case .rail, .compactRail:
            3
        }
    }

    var waveformBarSpacing: CGFloat {
        switch self {
        case .standard:
            2
        case .rail, .compactRail:
            2
        }
    }

    var waveformMinimumBarHeight: CGFloat {
        switch self {
        case .standard:
            5
        case .rail:
            4
        case .compactRail:
            3
        }
    }

    var waveformHeightScale: Double {
        switch self {
        case .standard:
            13
        case .rail:
            10
        case .compactRail:
            8
        }
    }
}

private struct HoldPhraseButton: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var viewModel: ListenerViewModel
    let direction: PhraseDirection
    var style: HoldPhraseButtonStyle = .standard
    @State private var isPressed = false
    @State private var didStartRecording = false
    @State private var holdTask: Task<Void, Never>?

    private let holdThresholdNanoseconds: UInt64 = 180_000_000

    var body: some View {
        VStack(spacing: style.spacing) {
            ZStack {
                Circle()
                    .fill(isRecordingVisual ? Color.red.opacity(0.18) : Color.accentColor.opacity(0.14))
                    .frame(width: style.circleSize, height: style.circleSize)
                    .scaleEffect(isRecordingVisual ? 1.14 : 1.0)
                    .animation(.easeInOut(duration: 0.35).repeatCount(isRecordingVisual ? 1000 : 1, autoreverses: true), value: isRecordingVisual)
                Image(systemName: isRecordingVisual ? "mic.fill" : "mic")
                    .font(.system(size: style.iconSize, weight: .semibold))
                    .foregroundStyle(isRecordingVisual ? .red : .accentColor)
            }

            Text(title)
                .font(.system(size: settings.transcriptFontSize * style.titleScale, weight: .semibold))
                .lineLimit(style == .rail ? 1 : 2)
                .minimumScaleFactor(0.72)
                .multilineTextAlignment(.center)

            if style != .standard {
                Text("\(direction.source.flag) to \(direction.target.flag)")
                    .font(.system(size: settings.transcriptFontSize * 0.62, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }

            WaveformView(
                level: viewModel.inputAudioLevel,
                isActive: isRecordingVisual,
                barCount: style.waveformBarCount,
                barWidth: style.waveformBarWidth,
                barSpacing: style.waveformBarSpacing,
                minimumBarHeight: style.waveformMinimumBarHeight,
                heightScale: style.waveformHeightScale
            )
                .frame(height: style.waveformHeight)
                .opacity(isPressed ? 1 : 0.35)
        }
            .frame(width: style.fixedWidth)
            .frame(maxWidth: style.maxWidth, minHeight: style.minHeight)
            .padding(.horizontal, style.horizontalPadding)
            .padding(.vertical, style.verticalPadding)
            .background(isPressed ? Color.accentColor.opacity(0.18) : Color.listenerSecondaryGroupedBackground, in: RoundedRectangle(cornerRadius: 8))
            .overlay {
                RoundedRectangle(cornerRadius: 8)
                    .stroke(isRecordingVisual ? Color.red : (isPressed ? Color.accentColor : Color.listenerSeparator), lineWidth: isPressed ? 2 : 1)
            }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        guard !isPressed else { return }
                        isPressed = true
                        didStartRecording = false
                        holdTask?.cancel()
                        holdTask = Task { @MainActor in
                            try? await Task.sleep(nanoseconds: holdThresholdNanoseconds)
                            guard !Task.isCancelled else { return }
                            didStartRecording = true
                            viewModel.startPhrase(direction)
                        }
                    }
                    .onEnded { _ in
                        holdTask?.cancel()
                        holdTask = nil
                        if didStartRecording {
                            viewModel.stopPhrase()
                        }
                        isPressed = false
                        didStartRecording = false
                    }
            )
            .accessibilityLabel("Hold to translate \(direction.source.name) to \(direction.target.name)")
    }

    private var isRecordingVisual: Bool {
        isPressed && didStartRecording
    }

    private var title: String {
        if isRecordingVisual {
            return "Recording"
        }

        switch style {
        case .standard:
            return direction.title
        case .rail, .compactRail:
            return "Hold"
        }
    }
}

private struct WaveformView: View {
    let level: Double
    let isActive: Bool
    var barCount = 14
    var barWidth: CGFloat = 4
    var barSpacing: CGFloat = 3
    var minimumBarHeight: CGFloat = 8
    var heightScale: Double = 34

    init(
        level: Double,
        isActive: Bool,
        barCount: Int = 14,
        barWidth: CGFloat = 4,
        barSpacing: CGFloat = 3,
        minimumBarHeight: CGFloat = 8,
        heightScale: Double = 34
    ) {
        self.level = level
        self.isActive = isActive
        self.barCount = barCount
        self.barWidth = barWidth
        self.barSpacing = barSpacing
        self.minimumBarHeight = minimumBarHeight
        self.heightScale = heightScale
    }

    var body: some View {
        HStack(alignment: .center, spacing: barSpacing) {
            ForEach(0..<barCount, id: \.self) { index in
                Capsule()
                    .fill(isActive ? Color.red.opacity(0.78) : Color.secondary.opacity(0.34))
                    .frame(width: barWidth, height: barHeight(index: index))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.easeOut(duration: 0.12), value: level)
        .animation(.easeInOut(duration: 0.18), value: isActive)
    }

    private func barHeight(index: Int) -> CGFloat {
        let pattern = [0.25, 0.58, 0.38, 0.78, 0.45, 0.92, 0.62, 0.35, 0.72, 0.52, 0.86, 0.42, 0.66, 0.30]
        let base = isActive ? max(level, 0.08) : 0.08
        let height = Double(minimumBarHeight) + base * pattern[index % pattern.count] * heightScale
        return CGFloat(height)
    }
}

struct TranscriptEntryCard: View {
    @EnvironmentObject private var viewModel: ListenerViewModel
    let entry: TranscriptEntry
    var isRecordingPreview = false

    var body: some View {
        let text = entry.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let targetLanguage = viewModel.counterpartLanguage(for: entry)
        let context = viewModel.contextText(for: entry)

        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(entry.isPhrase ? "Held" : entry.laneKind.title)
                    .font(.system(size: viewModel.settings.transcriptFontSize * 0.72, weight: .semibold))
                    .foregroundStyle(entry.isPhrase ? .orange : (entry.laneKind == .source ? .blue : .green))
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
                if entry.isTranslating {
                    Text("Working")
                        .font(.system(size: viewModel.settings.transcriptFontSize * 0.56, weight: .semibold))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(.green.opacity(0.12), in: Capsule())
                        .foregroundStyle(.green)
                } else if !entry.isFinal {
                    Text("Live")
                        .font(.system(size: viewModel.settings.transcriptFontSize * 0.56, weight: .semibold))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(.blue.opacity(0.12), in: Capsule())
                        .foregroundStyle(.blue)
                } else if entry.isUncertain {
                    Text("Uncertain")
                        .font(.system(size: viewModel.settings.transcriptFontSize * 0.56, weight: .semibold))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(.orange.opacity(0.14), in: Capsule())
                        .foregroundStyle(.orange)
                }
                Spacer()
                if isRecordingPreview {
                    Text("Recording")
                        .font(.system(size: viewModel.settings.transcriptFontSize * 0.58, weight: .semibold))
                        .lineLimit(1)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(.red.opacity(0.12), in: Capsule())
                        .foregroundStyle(.red)
                } else {
                    TranscriptTimestamp(date: entry.createdAt)
                }
            }

            if entry.isTranslating {
                TranslationActivityIndicator(fontSize: viewModel.settings.transcriptFontSize)
            } else if !text.isEmpty {
                TranscriptTextBlock(
                    entryID: entry.id,
                    title: entry.language.displayName,
                    text: text,
                    source: entry.language,
                    target: targetLanguage,
                    context: context
                )

                if let activity = viewModel.speechActivity,
                   activity.entryID == entry.id {
                    TranscriptSpeechActivityIndicator(
                        phase: activity.phase,
                        fontSize: viewModel.settings.transcriptFontSize
                    )
                }
            }
        }
        .padding(12)
        .background(Color.listenerBackground, in: RoundedRectangle(cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color.listenerSeparator, lineWidth: 0.5)
        }
    }
}

private struct TranslationActivityIndicator: View {
    let fontSize: Double

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.32)) { timeline in
            let phase = Int(timeline.date.timeIntervalSinceReferenceDate / 0.32) % 3

            HStack(spacing: 7) {
                Text("Translating")
                    .font(.system(size: fontSize, weight: .medium))
                    .foregroundStyle(.secondary)

                HStack(spacing: 4) {
                    ForEach(0..<3, id: \.self) { index in
                        Circle()
                            .fill(Color.green)
                            .frame(width: 6, height: 6)
                            .scaleEffect(index == phase ? 1.25 : 0.8)
                            .opacity(index == phase ? 1 : 0.3)
                            .animation(.easeInOut(duration: 0.24), value: phase)
                    }
                }
                .frame(width: 30, alignment: .leading)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Translating")
        }
    }
}

private struct TranscriptSpeechActivityIndicator: View {
    let phase: SpeechActivityPhase
    let fontSize: Double

    var body: some View {
        HStack(spacing: 7) {
            if phase == .generating {
                ProgressView()
                    .controlSize(.small)
            } else {
                Image(systemName: "speaker.wave.2.fill")
                    .foregroundStyle(.blue)
            }

            Text(phase == .generating ? "Generating speech…" : "Speaking")
                .font(.system(size: fontSize * 0.72, weight: .semibold))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(Color.blue.opacity(0.1), in: Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(phase == .generating ? "Generating speech" : "Speaking")
    }
}

private struct TranscriptTimestamp: View {
    @EnvironmentObject private var viewModel: ListenerViewModel
    let date: Date

    var body: some View {
        Text(DateFormatter.localizedString(from: date, dateStyle: .none, timeStyle: .medium))
            .font(.system(size: viewModel.settings.transcriptFontSize * 0.66))
            .foregroundStyle(.secondary)
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.72)
    }
}

private struct TranscriptTextBlock: View {
    @EnvironmentObject private var viewModel: ListenerViewModel
    let entryID: UUID
    let title: String
    let text: String
    let source: LanguageOption
    let target: LanguageOption
    let context: String
    @State private var isShowingActions = false
    @State private var isShowingCopiedConfirmation = false
    @State private var copyFeedbackTask: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: viewModel.settings.transcriptFontSize * 0.72, weight: .semibold))
                .foregroundStyle(.secondary)

            Text(text)
                .font(.system(size: viewModel.settings.transcriptFontSize))
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .contentShape(Rectangle())
        .overlay(alignment: .topLeading) {
            if isShowingCopiedConfirmation {
                Label("Copied", systemImage: "checkmark.circle.fill")
                    .font(.system(size: max(12, viewModel.settings.transcriptFontSize * 0.7), weight: .semibold))
                    .foregroundStyle(.green)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(Color.listenerBackground, in: Capsule())
                    .overlay {
                        Capsule()
                            .stroke(Color.green, lineWidth: 1.5)
                    }
                    .shadow(color: .black.opacity(0.24), radius: 6, x: 0, y: 2)
                    .transition(.opacity.combined(with: .scale(scale: 0.94)))
                    .accessibilityLabel("Copied to clipboard")
                    .zIndex(1)
            } else if isShowingActions {
                TranscriptBubbleActionStrip(
                    onSpeak: speak,
                    onCopy: copy,
                    onStudy: study
                )
                .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .topLeading)))
                .zIndex(1)
            }
        }
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.45)
                .onEnded { _ in
                    copyFeedbackTask?.cancel()
                    withAnimation(.easeOut(duration: 0.14)) {
                        isShowingCopiedConfirmation = false
                        isShowingActions = true
                    }
                }
        )
        .onDisappear {
            copyFeedbackTask?.cancel()
        }
    }

    private func speak() {
        withAnimation(.easeOut(duration: 0.12)) {
            isShowingActions = false
        }
        viewModel.speak(text, language: source, entryID: entryID)
    }

    private func copy() {
        copyToPasteboard(text)
        copyFeedbackTask?.cancel()
        withAnimation(.easeOut(duration: 0.12)) {
            isShowingActions = false
            isShowingCopiedConfirmation = true
        }
        copyFeedbackTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_350_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeIn(duration: 0.15)) {
                isShowingCopiedConfirmation = false
            }
        }
    }

    private func study() {
        withAnimation(.easeOut(duration: 0.12)) {
            isShowingActions = false
        }
        viewModel.study(text, context: context, sourceLanguage: source, targetLanguage: target)
    }
}

private struct TranscriptBubbleActionStrip: View {
    @EnvironmentObject private var viewModel: ListenerViewModel
    let onSpeak: () -> Void
    let onCopy: () -> Void
    let onStudy: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            actionButton(title: "Speak", systemImage: "speaker.wave.2", action: onSpeak)
            actionButton(title: "Copy", systemImage: "doc.on.doc", action: onCopy)
            actionButton(title: "Study", systemImage: "book", action: onStudy)
        }
        .font(.system(size: max(12, viewModel.settings.transcriptFontSize * 0.66), weight: .semibold))
        .padding(6)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color.listenerSeparator, lineWidth: 0.5)
        }
        .shadow(color: .black.opacity(0.16), radius: 8, x: 0, y: 3)
    }

    private func actionButton(title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .labelStyle(.titleAndIcon)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .buttonStyle(.bordered)
        .controlSize(.regular)
        .frame(minHeight: 36)
    }
}

private extension View {
    @ViewBuilder
    func listenerNavigationBarHidden(_ hidden: Bool) -> some View {
        #if canImport(UIKit)
        if hidden {
            toolbar(.hidden, for: .navigationBar)
        } else {
            self
        }
        #else
        self
        #endif
    }

    @ViewBuilder
    func listenerTextInputPlain() -> some View {
        #if canImport(UIKit)
        textInputAutocapitalization(.never)
        #else
        self
        #endif
    }

    @ViewBuilder
    func listenerFullScreenModal<Content: View>(
        isPresented: Binding<Bool>,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        #if os(iOS)
        fullScreenCover(isPresented: isPresented, content: content)
        #else
        sheet(isPresented: isPresented, content: content)
        #endif
    }
}

extension Color {
    static var listenerBackground: Color {
        #if canImport(UIKit)
        Color(.systemBackground)
        #elseif canImport(AppKit)
        Color(nsColor: .textBackgroundColor)
        #else
        Color(.background)
        #endif
    }

    static var listenerGroupedBackground: Color {
        #if canImport(UIKit)
        Color(.systemGroupedBackground)
        #elseif canImport(AppKit)
        Color(nsColor: .windowBackgroundColor)
        #else
        Color(.background)
        #endif
    }

    static var listenerSecondaryGroupedBackground: Color {
        #if canImport(UIKit)
        Color(.secondarySystemGroupedBackground)
        #elseif canImport(AppKit)
        Color(nsColor: .controlBackgroundColor)
        #else
        Color(.secondary.opacity(0.12))
        #endif
    }

    static var listenerSeparator: Color {
        #if canImport(UIKit)
        Color(.separator)
        #elseif canImport(AppKit)
        Color(nsColor: .separatorColor)
        #else
        Color(.secondary.opacity(0.35))
        #endif
    }
}

private func connectionTitle(_ state: ConnectionState) -> String {
    switch state {
    case .connecting:
        "Connecting..."
    case .reconnecting:
        "Reconnecting..."
    case .disconnected:
        "Not connected"
    case .listening:
        "Listening"
    case .failed(let message):
        "Error: \(message)"
    }
}

func conversationPaneStatusTitle(_ state: ConnectionState, language: LanguageOption) -> String {
    switch state {
    case .connecting:
        "Connecting for \(language.displayName)..."
    case .reconnecting:
        "Reconnecting for \(language.displayName)..."
    case .disconnected:
        "Ready for \(language.displayName)"
    case .listening:
        "Listening for \(language.displayName)"
    case .failed(let message):
        "Error for \(language.displayName): \(message)"
    }
}

private func copyToPasteboard(_ text: String) {
    #if canImport(UIKit)
    UIPasteboard.general.string = text
    #elseif canImport(AppKit)
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
    #endif
}

// Audio meter updates should not rebuild a presented menu while a tap is in progress.
private struct SpokenTranslationMenu: View {
    let viewModel: ListenerViewModel
    let output: LiveSpeechOutput
    let isListening: Bool
    let isMuted: Bool
    let source: LanguageOption
    let target: LanguageOption

    @State private var isPresented = false

    var body: some View {
        let languages = source == target ? [source] : [source, target]
        let label: String
        switch output {
        case .silent: label = "Silent"
        case .language(let id): label = "Hear " + LanguageOption.option(for: id).name
        case .interpreter: label = isMuted ? "Interpreter muted" : "Two-way interpreter"
        }
        return Button {
            isPresented = true
        } label: {
            Image(systemName: output == .silent || isMuted ? "speaker.slash" : "speaker.wave.2.fill")
                .frame(minWidth: 36, minHeight: 32)
        }
        .accessibilityLabel("Spoken translation")
        .accessibilityValue(label)
        .help("Spoken translation · " + label)
        .popover(isPresented: $isPresented) {
            VStack(alignment: .leading, spacing: 0) {
                if output == .interpreter && isListening {
                    Button(isMuted ? "Unmute interpreter" : "Mute interpreter") {
                        isPresented = false
                        viewModel.toggleInterpreterMute()
                    }
                    .padding(.horizontal, 12)
                    .frame(minHeight: 44)
                    Divider()
                }
                choice("Silent", .silent)
                ForEach(languages.filter { RealtimeTranslationCapabilities.supportsOutput(languageID: $0.id) }) { language in
                    choice("Hear \(language.name)", .language(language.id))
                }
                choice("Two-way interpreter (GPT-Live, experimental)", .interpreter)
                    .disabled(source == target)
            }
            .buttonStyle(.plain)
            .padding(8)
            .frame(idealWidth: 280)
            .presentationCompactAdaptation(.popover)
        }
    }

    private func choice(_ title: String, _ mode: LiveSpeechOutput) -> some View {
        Button {
            isPresented = false
            viewModel.setLiveSpeechOutput(mode)
        } label: {
            HStack {
                Text(title)
                Spacer()
                Image(systemName: "checkmark")
                    .opacity(output == mode ? 1 : 0)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .accessibilityAddTraits(output == mode ? .isSelected : [])
    }
}
