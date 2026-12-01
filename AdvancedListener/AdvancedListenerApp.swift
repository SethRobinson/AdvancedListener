import SwiftUI

@main
struct AdvancedListenerApp: App {
    @StateObject private var settings: AppSettings
    @StateObject private var viewModel: ListenerViewModel

    init() {
        let launchConfiguration = LaunchConfiguration.current()
        let settings = AppSettings(launchConfiguration: launchConfiguration)
        #if DEBUG && targetEnvironment(simulator)
        if ProcessInfo.processInfo.environment["ADVANCED_LISTENER_DEMO_LARGE_CAPTIONS"] == "1" {
            settings.setTranscriptFontSize(24)
        }
        #endif
        _settings = StateObject(wrappedValue: settings)
        _viewModel = StateObject(wrappedValue: ListenerViewModel(
            settings: settings,
            launchConfiguration: launchConfiguration
        ))
    }

    var body: some Scene {
        WindowGroup {
            ListenerLaunchContainer {
                MainView()
                    .environmentObject(settings)
                    .environmentObject(viewModel)
            }
        }
    }
}

/// A short introduction on a new window, without delaying app initialization.
struct ListenerLaunchContainer<Content: View>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isShowingSplash = true
    @ViewBuilder let content: () -> Content

    var body: some View {
        ZStack {
            content()
                .accessibilityHidden(isShowingSplash)
                .allowsHitTesting(!isShowingSplash)

            if isShowingSplash {
                ListenerSplashView()
                    .transition(.opacity)
                    .zIndex(1)
                    .onTapGesture { dismissSplash() }
                    .accessibilityAction(named: "Open Listener") { dismissSplash() }
            }
        }
        .task {
            do {
                try await Task.sleep(for: .seconds(1.8))
                dismissSplash()
            } catch {
                // View teardown cancels the introduction.
            }
        }
    }

    private func dismissSplash() {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.3)) {
            isShowingSplash = false
        }
    }
}

struct ListenerSplashView: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.04, green: 0.10, blue: 0.19),
                         Color(red: 0.05, green: 0.22, blue: 0.28)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            VStack(spacing: 24) {
                Spacer()

                Image(systemName: "waveform")
                    .font(.system(size: 58, weight: .medium))
                    .foregroundStyle(Color(red: 0.46, green: 0.91, blue: 0.84))
                    .frame(width: 132, height: 132)
                    .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 32))
                    .overlay {
                        RoundedRectangle(cornerRadius: 32)
                            .stroke(.white.opacity(0.12), lineWidth: 1)
                    }
                    .accessibilityHidden(true)

                VStack(spacing: 12) {
                    Text("Advanced Listener")
                        .font(.system(.largeTitle, design: .rounded, weight: .bold))
                        .foregroundStyle(.white)
                    Text("Live transcription and translation")
                        .font(.title3)
                        .foregroundStyle(.white.opacity(0.76))
                }
                .multilineTextAlignment(.center)

                Text(AppVersion.display)
                    .font(.subheadline.monospacedDigit().weight(.medium))
                    .foregroundStyle(.white.opacity(0.9))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(.white.opacity(0.08), in: Capsule())

                Spacer()

                Text("By Seth A. Robinson")
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.62))
                    .padding(.bottom, 24)
            }
            .padding(28)
        }
    }
}

enum AppVersion {
    static var display: String {
        let version = (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !version.isEmpty else { return "V1.00" }
        let components = version.split(separator: ".")
        if components.count == 1, let major = Int(components[0]) {
            return "V\(major).00"
        }
        if components.count == 2, let major = Int(components[0]), let minor = Int(components[1]) {
            return String(format: "V%d.%02d", major, minor)
        }
        return "V\(version)"
    }
}
