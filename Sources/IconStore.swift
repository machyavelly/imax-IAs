import AppKit
import SwiftUI

/// How the sidebar icons are drawn.
enum IconStyle: String, CaseIterable, Identifiable {
    case adaptive   // dark glyphs in light mode, light glyphs in dark mode
    case colorful   // each service's full-color mark
    case blue       // every mark in one blue

    var id: String { rawValue }

    var title: String {
        switch self {
        case .adaptive: return L("Match system")
        case .colorful: return L("Colorful")
        case .blue: return L("Blue")
        }
    }
}

/// Loads the icon files bundled with the app: `<id>_light.png`, `<id>_dark.png`,
/// `<id>_color.png` and `<id>_blue.png` inside Resources/icons. Anything without a file falls back
/// to an SF Symbol, so dropping new PNGs in is all it takes to add a mark.
enum ServiceIcons {

    private static var cache: [String: NSImage?] = [:]
    private static var scaledCache: [String: NSImage] = [:]

    /// The icon redrawn at exactly the pixels it takes on screen. The PNGs are
    /// 512 px; letting the view shrink them to 18 pt in one step leaves jagged
    /// edges, so they are downsampled here once, with high-quality filtering.
    static func image(id: String, style: IconStyle, dark: Bool,
                      points: CGFloat, scale: CGFloat) -> NSImage? {
        guard let source = image(id: id, style: style, dark: dark) else { return nil }
        let pixels = max(1, Int((points * max(scale, 1)).rounded()))
        let key = "\(ObjectIdentifier(source).hashValue)-\(pixels)"
        if let cached = scaledCache[key] { return cached }

        var rect = CGRect(origin: .zero, size: source.size)
        guard let cg = source.cgImage(forProposedRect: &rect, context: nil, hints: nil),
              let context = CGContext(data: nil, width: pixels, height: pixels,
                                      bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return source }

        // Step down by halves first, then to the final size: each pass stays
        // within the range where the filter averages every source pixel.
        var current = cg
        while current.width / 2 >= pixels * 2,
              let half = CGContext(data: nil, width: current.width / 2, height: current.height / 2,
                                   bitsPerComponent: 8, bytesPerRow: 0,
                                   space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                   bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
            half.interpolationQuality = .high
            half.draw(current, in: CGRect(x: 0, y: 0, width: half.width, height: half.height))
            guard let next = half.makeImage() else { break }
            current = next
        }
        context.interpolationQuality = .high
        context.draw(current, in: CGRect(x: 0, y: 0, width: pixels, height: pixels))
        guard let scaled = context.makeImage() else { return source }

        let result = NSImage(cgImage: scaled, size: NSSize(width: points, height: points))
        scaledCache[key] = result
        return result
    }

    static func image(id: String, style: IconStyle, dark: Bool) -> NSImage? {
        let variant: String
        switch style {
        case .colorful: variant = "color"
        case .blue: variant = "blue"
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
