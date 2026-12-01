import SwiftUI

struct AboutView: View {
    @Environment(\.dismiss) private var dismiss

    private let websiteURL = URL(string: "https://rtsoft.com")!

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    Image("SethFamilyJapan")
                        .resizable()
                        .scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(.quaternary, lineWidth: 1)
                        }
                        .shadow(color: .black.opacity(0.12), radius: 12, y: 5)
                        .accessibilityLabel("Seth A. Robinson and family in Japan")

                    VStack(spacing: 8) {
                        Text("Advanced Listener")
                            .font(.title2.weight(.bold))
                            .multilineTextAlignment(.center)

                        Text(AppVersion.display)
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(.secondary)

                        Text("Created by Seth A. Robinson")
                            .font(.headline)
                            .multilineTextAlignment(.center)
                    }

                    Text("Hi, I'm Seth.  I've been living in Japan for over twenty years, and I'm constantly writing apps to help me survive here.  Got a suggestion or comment?  Drop me a line!")
                        .font(.body)
                        .lineSpacing(4)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    Link(destination: websiteURL) {
                        Label("rtsoft.com", systemImage: "globe")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                }
                .frame(maxWidth: 620)
                .padding()
                .frame(maxWidth: .infinity)
            }
            .navigationTitle("About")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
        }
    }
}
