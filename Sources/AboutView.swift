import SwiftUI

struct AboutView: View {
    @Environment(\.openWindow) private var openWindow

    /// Pulled from Info.plist so it always matches the build.
    private var version: String {
        let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "2.1.13"
        return L("Version %@", short)
    }

    private var copyright: String {
        Bundle.main.infoDictionary?["NSHumanReadableCopyright"] as? String ?? "Machyavelly Inc. 2026"
    }

    var body: some View {
        VStack(spacing: 16) {
            appIcon

            VStack(spacing: 4) {
                Text("iMax IA")
                    .font(.system(size: 22, weight: .semibold))
                Text(version)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Divider().frame(width: 240)

            VStack(spacing: 6) {
                Text(copyright)
                    .font(.callout)
                Text("ChatGPT, Claude, Gemini and Grok in one native window.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            Button("What's New") { openWindow(id: "whatsnew") }
                .controlSize(.large)

            Text("ChatGPT, Claude, Gemini and Grok, and their respective logos, are trademarks of OpenAI, Anthropic, Google and xAI. The logos are used here only to identify each service. iMax IA is an independent client and is not affiliated with, endorsed by or sponsored by any of these companies.")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 330)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(26)
        .frame(width: 400)
    }

    /// The logo shipped in the bundle, falling back to the app icon.
    private var logo: NSImage? {
        // The app icon carries its own dark background, so it reads in both themes.
        if let icon = NSImage(named: "AppIcon") { return icon }
        if let url = Bundle.main.url(forResource: "logo-imax", withExtension: "png"),
           let image = NSImage(contentsOf: url) {
            return image
        }
        return nil
    }

    private var appIcon: some View {
        Group {
            if let icon = logo {
                Image(nsImage: icon).resizable().interpolation(.high)
            } else {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(LinearGradient(colors: [Color(hex: 0x3A3A3C), Color(hex: 0x1C1C1E)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay(
                        Text("iM")
                            .font(.system(size: 32, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white)
                    )
            }
        }
        .frame(width: 84, height: 84)
        .shadow(radius: 5, y: 3)
    }
}
