import AppKit
import SwiftUI

/// How the sidebar icons are drawn.
enum IconStyle: String, CaseIterable, Identifiable {
    case adaptive   // dark glyphs in light mode, light glyphs in dark mode
    case colorful   // each service's full-color mark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .adaptive: return L("Match system")
        case .colorful: return L("Colorful")
        }
    }
}

/// Loads the icon files bundled with the app: `<id>_light.png`, `<id>_dark.png`
/// and `<id>_color.png` inside Resources/icons. Anything without a file falls back
/// to an SF Symbol, so dropping new PNGs in is all it takes to add a mark.
enum ServiceIcons {

    private static var cache: [String: NSImage?] = [:]

    static func image(id: String, style: IconStyle, dark: Bool) -> NSImage? {
        let variant: String
        switch style {
        case .colorful: variant = "color"
        case .adaptive: variant = dark ? "dark" : "light"
        }
        return image(named: "\(id)_\(variant)") ?? image(named: "\(id)_color")
    }

    static func image(for service: AIService, style: IconStyle, dark: Bool) -> NSImage? {
        image(id: service.id, style: style, dark: dark)
    }

    static func hasIcon(id: String) -> Bool {
        image(named: "\(id)_color") != nil || image(named: "\(id)_light") != nil
    }

    private static func image(named name: String) -> NSImage? {
        if let cached = cache[name] { return cached }

        let url = Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "icons")
            ?? Bundle.main.url(forResource: name, withExtension: "png")
        let image = url.flatMap { NSImage(contentsOf: $0) }
        cache[name] = image
        return image
    }
}
