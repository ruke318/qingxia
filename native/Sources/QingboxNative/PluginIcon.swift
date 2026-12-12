import AppKit
import QingboxCore

@MainActor enum PluginIcon {
    struct BadgeSpec {
        let symbolName: String
        let background: NSColor
        let foreground: NSColor
    }

    private static var assets: [String: NSImage] = [:]
    private static var badges: [String: NSImage] = [:]

    static var fallback: NSImage {
        asset("fallback", directory: "PluginIcons") ?? NSImage(size: NSSize(width: 28, height: 28))
    }

    static func badgeSpec(for id: String) -> BadgeSpec? {
        let normalized = String(id.split(separator: ":", maxSplits: 1).first ?? "")
        switch normalized {
        case "screenshot":
            return BadgeSpec(
                symbolName: "scissors",
                background: NSColor(srgbRed: 10 / 255, green: 132 / 255, blue: 1, alpha: 0.15),
                foreground: NSColor(srgbRed: 0, green: 122 / 255, blue: 1, alpha: 1)
            )
        case "recording":
            return BadgeSpec(
                symbolName: "record.circle",
                background: NSColor(srgbRed: 239 / 255, green: 68 / 255, blue: 68 / 255, alpha: 0.14),
                foreground: NSColor(srgbRed: 229 / 255, green: 72 / 255, blue: 77 / 255, alpha: 1)
            )
        case "long-capture", "long-screenshot":
            return BadgeSpec(
                symbolName: "rectangle.expand.vertical",
                background: NSColor(srgbRed: 99 / 255, green: 102 / 255, blue: 241 / 255, alpha: 0.15),
                foreground: NSColor(srgbRed: 91 / 255, green: 91 / 255, blue: 214 / 255, alpha: 1)
            )
        case "clipboard-history":
            return BadgeSpec(
                symbolName: "doc.on.clipboard",
                background: NSColor(srgbRed: 16 / 255, green: 185 / 255, blue: 129 / 255, alpha: 0.15),
                foreground: NSColor(srgbRed: 16 / 255, green: 185 / 255, blue: 129 / 255, alpha: 1)
            )
        case "hosts-switch":
            return BadgeSpec(
                symbolName: "network",
                background: NSColor(srgbRed: 245 / 255, green: 158 / 255, blue: 11 / 255, alpha: 0.16),
                foreground: NSColor(srgbRed: 217 / 255, green: 119 / 255, blue: 6 / 255, alpha: 1)
            )
        case "json-tools":
            return BadgeSpec(
                symbolName: "curlybraces",
                background: NSColor(srgbRed: 139 / 255, green: 92 / 255, blue: 246 / 255, alpha: 0.15),
                foreground: NSColor(srgbRed: 124 / 255, green: 58 / 255, blue: 237 / 255, alpha: 1)
            )
        case "crypto-tools":
            return BadgeSpec(
                symbolName: "lock.shield",
                background: NSColor(srgbRed: 6 / 255, green: 182 / 255, blue: 212 / 255, alpha: 0.15),
                foreground: NSColor(srgbRed: 8 / 255, green: 145 / 255, blue: 178 / 255, alpha: 1)
            )
        case "qr-tools":
            return BadgeSpec(
                symbolName: "qrcode",
                background: NSColor(srgbRed: 59 / 255, green: 130 / 255, blue: 246 / 255, alpha: 0.15),
                foreground: NSColor(srgbRed: 37 / 255, green: 99 / 255, blue: 235 / 255, alpha: 1)
            )
        case "timestamp-tools":
            return BadgeSpec(
                symbolName: "clock",
                background: NSColor(srgbRed: 249 / 255, green: 115 / 255, blue: 22 / 255, alpha: 0.15),
                foreground: NSColor(srgbRed: 234 / 255, green: 88 / 255, blue: 12 / 255, alpha: 1)
            )
        case "settings":
            return BadgeSpec(
                symbolName: "gearshape",
                background: NSColor(srgbRed: 100 / 255, green: 116 / 255, blue: 139 / 255, alpha: 0.15),
                foreground: NSColor(srgbRed: 71 / 255, green: 85 / 255, blue: 105 / 255, alpha: 1)
            )
        default:
            return nil
        }
    }

    static func builtin(_ id: String, size: CGFloat = 28, cornerRadius: CGFloat? = nil) -> NSImage? {
        let normalized = String(id.split(separator: ":", maxSplits: 1).first ?? "")
        guard let spec = badgeSpec(for: normalized) else { return nil }
        let radius = cornerRadius ?? (size * 0.25)
        let cacheKey = "\(normalized)@\(String(format: "%.1f", size))@\(String(format: "%.1f", radius))"
        if let cached = badges[cacheKey] { return cached }
        let image = renderBadge(spec: spec, size: size, cornerRadius: radius)
        badges[cacheKey] = image
        return image
    }

    private static func renderBadge(spec: BadgeSpec, size: CGFloat, cornerRadius: CGFloat) -> NSImage {
        let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            let path = NSBezierPath(roundedRect: rect, xRadius: cornerRadius, yRadius: cornerRadius)
            spec.background.setFill()
            path.fill()

            let pointSize = size * 0.52
            let cfg = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .medium)
                .applying(.init(paletteColors: [spec.foreground]))
            if let symbol = NSImage(systemSymbolName: spec.symbolName, accessibilityDescription: nil)?
                .withSymbolConfiguration(cfg) {
                let raw = symbol.size
                let maxSide = size * 0.60
                let scale = min(1, maxSide / max(1, max(raw.width, raw.height)))
                let drawW = raw.width * scale
                let drawH = raw.height * scale
                let target = NSRect(
                    x: (rect.width - drawW) / 2,
                    y: (rect.height - drawH) / 2,
                    width: drawW,
                    height: drawH
                )
                symbol.draw(in: target)
            }
            return true
        }
        image.isTemplate = false
        return image
    }

    static func settings(_ id: String) -> NSImage {
        asset(id, directory: "SettingsIcons") ?? asset("plugins", directory: "SettingsIcons") ?? fallback
    }

    static func load(root: URL, path: String) -> NSImage? {
        guard let url = try? PluginManifest.resolveAsset(root: root, path: path),
              ["svg", "png", "jpg", "jpeg", "webp"].contains(url.pathExtension.lowercased()),
              let file = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? file.close() }
        guard let bytes = try? file.read(upToCount: 256 * 1024 + 1), bytes.count <= 256 * 1024,
              let image = NSImage(data: bytes), image.isValid else { return nil }
        return image
    }

    private static func asset(_ name: String, directory: String) -> NSImage? {
        let key = "\(directory)/\(name)"
        if let image = assets[key] { return image }
        // 分发应用只读随包资源，避免缺失图标触发 SwiftPM 资源包的致命错误。
        let packaged = Bundle.main.resourceURL?.appendingPathComponent(directory).appendingPathComponent(name + ".svg")
        let url: URL?
        if Bundle.main.bundleURL.pathExtension == "app" {
            url = packaged
        } else {
            url = packaged.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil }
                ?? Bundle.module.url(forResource: name, withExtension: "svg", subdirectory: directory)
        }
        guard let url, let image = NSImage(contentsOf: url), image.isValid else { return nil }
        assets[key] = image
        return image
    }
}
