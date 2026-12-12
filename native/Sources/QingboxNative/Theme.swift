import AppKit

@MainActor enum Theme {
    static let accentDidChangeNotification = Notification.Name("QingboxThemeAccentDidChange")

    enum Radius {
        static let window: CGFloat = 16
        static let card: CGFloat = 10
        static let row: CGFloat = 9
        static let input: CGFloat = 8
        static let button: CGFloat = 7
        static let keycap: CGFloat = 5
    }

    enum Font {
        static let search = NSFont.systemFont(ofSize: 18, weight: .regular)
        static let pageTitle = NSFont.systemFont(ofSize: 18, weight: .semibold)
        static let sectionHeader = NSFont.systemFont(ofSize: 11, weight: .semibold)
        static let rowTitle = NSFont.systemFont(ofSize: 13.5, weight: .medium)
        static let body = NSFont.systemFont(ofSize: 13.5, weight: .regular)
        static let control = NSFont.systemFont(ofSize: 12, weight: .medium)
        static let secondary = NSFont.systemFont(ofSize: 12, weight: .regular)
        static let caption = NSFont.systemFont(ofSize: 11, weight: .regular)
        static let captionNumeric = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        static let keycap = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
    }

    struct AccentPalette: Equatable {
        let accent: NSColor
        let accentHover: NSColor
        let onAccent: NSColor
        let accentText: NSColor
        let accentSoft: NSColor
        let accentSoftHover: NSColor
        let selected: NSColor
        let accentBorder: NSColor
        let selection: NSColor
        let focus: NSColor

        let red: CGFloat
        let green: CGFloat
        let blue: CGFloat
        let relativeLuminance: CGFloat

        static let macOSBlue = AccentPalette(baseColor: NSColor(srgbRed: 0, green: 122 / 255, blue: 1, alpha: 1))
        static let lightReferenceLuminance: CGFloat = Self.luminance(r: 242 / 255, g: 244 / 255, b: 247 / 255)

        init(baseColor: NSColor) {
            let resolved = Self.resolveSRGB(baseColor)
            var r: CGFloat = 0
            var g: CGFloat = 122 / 255
            var b: CGFloat = 1
            var a: CGFloat = 1
            resolved.getRed(&r, green: &g, blue: &b, alpha: &a)
            r = Self.clamp(r)
            g = Self.clamp(g)
            b = Self.clamp(b)

            self.red = r
            self.green = g
            self.blue = b
            let lum = Self.luminance(r: r, g: g, b: b)
            self.relativeLuminance = lum

            let base = NSColor(srgbRed: r, green: g, blue: b, alpha: 1)
            self.accent = base

            var h: CGFloat = 0
            var s: CGFloat = 0
            var br: CGFloat = 0
            var ha: CGFloat = 1
            base.getHue(&h, saturation: &s, brightness: &br, alpha: &ha)

            // Hover 加深约 9%，覆盖彩色与石墨灰（低饱和度）。
            let hoverBrightness = Self.clamp(br * 0.91)
            let hoverSaturation = s > 0.02 ? Self.clamp(s * 1.04) : s
            self.accentHover = NSColor(hue: h, saturation: hoverSaturation, brightness: hoverBrightness, alpha: 1)
                .usingColorSpace(.sRGB) ?? NSColor(srgbRed: r * 0.91, green: g * 0.91, blue: b * 0.91, alpha: 1)

            // L > 0.45（如系统黄）自动切深墨 #1c2128，否则纯白 #ffffff。
            self.onAccent = lum > 0.45
                ? NSColor(srgbRed: 28 / 255, green: 33 / 255, blue: 40 / 255, alpha: 1)
                : NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)

            // L > 0.20 或在浅玻璃参考面上对比度不足 4.5:1 时，按 HSB 压低亮度保可读性。
            if lum > 0.20 || Self.contrastRatio(lum, Self.lightReferenceLuminance) < 4.5 {
                let targetSaturation = s > 0.05 ? max(s, min(0.95, s * 1.08)) : s
                var low: CGFloat = 0
                var high: CGFloat = br
                var best = NSColor(hue: h, saturation: targetSaturation, brightness: 0, alpha: 1)
                    .usingColorSpace(.sRGB) ?? NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)
                for _ in 0..<24 {
                    let mid = (low + high) * 0.5
                    let candidate = NSColor(hue: h, saturation: targetSaturation, brightness: mid, alpha: 1)
                        .usingColorSpace(.sRGB) ?? base
                    let candidateLum = Self.luminance(of: candidate)
                    if Self.contrastRatio(candidateLum, Self.lightReferenceLuminance) >= 4.55 {
                        best = candidate
                        low = mid
                    } else {
                        high = mid
                    }
                }
                self.accentText = best
            } else {
                self.accentText = base
            }

            self.accentSoft = base.withAlphaComponent(0.12)
            self.accentSoftHover = base.withAlphaComponent(0.18)
            self.selected = base.withAlphaComponent(0.14)
            self.accentBorder = base.withAlphaComponent(0.30)
            self.selection = base.withAlphaComponent(0.22)
            self.focus = base.withAlphaComponent(0.45)
        }

        static func systemCurrent() -> AccentPalette {
            var color = NSColor(srgbRed: 0, green: 122 / 255, blue: 1, alpha: 1)
            if let aqua = NSAppearance(named: .aqua) {
                aqua.performAsCurrentDrawingAppearance {
                    color = NSColor.controlAccentColor.usingColorSpace(.sRGB) ?? color
                }
            } else if let converted = NSColor.controlAccentColor.usingColorSpace(.sRGB) {
                color = converted
            }
            return AccentPalette(baseColor: color)
        }

        static func luminance(r: CGFloat, g: CGFloat, b: CGFloat) -> CGFloat {
            func linear(_ channel: CGFloat) -> CGFloat {
                let c = clamp(channel)
                return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
        }

        static func luminance(of color: NSColor) -> CGFloat {
            let resolved = resolveSRGB(color)
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 1
            resolved.getRed(&r, green: &g, blue: &b, alpha: &a)
            return luminance(r: r, g: g, b: b)
        }

        static func contrastRatio(_ l1: CGFloat, _ l2: CGFloat) -> CGFloat {
            let lighter = max(l1, l2)
            let darker = min(l1, l2)
            return (lighter + 0.05) / (darker + 0.05)
        }

        static func contrastRatio(_ c1: NSColor, _ c2: NSColor) -> CGFloat {
            contrastRatio(luminance(of: c1), luminance(of: c2))
        }

        var accentHex: String { Self.hex(accent) }
        var accentHoverHex: String { Self.hex(accentHover) }
        var onAccentHex: String { Self.hex(onAccent) }
        var accentTextHex: String { Self.hex(accentText) }
        var accentSoftCSS: String { Self.rgba(accent, alpha: 0.12) }
        var accentSoftHoverCSS: String { Self.rgba(accent, alpha: 0.18) }
        var selectedCSS: String { Self.rgba(accent, alpha: 0.14) }
        var accentBorderCSS: String { Self.rgba(accent, alpha: 0.30) }
        var selectionCSS: String { Self.rgba(accent, alpha: 0.22) }
        var focusCSS: String { Self.rgba(accent, alpha: 0.45) }

        static func hex(_ color: NSColor) -> String {
            let resolved = resolveSRGB(color)
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 1
            resolved.getRed(&r, green: &g, blue: &b, alpha: &a)
            return String(format: "#%02x%02x%02x", Int((clamp(r) * 255).rounded()), Int((clamp(g) * 255).rounded()), Int((clamp(b) * 255).rounded()))
        }

        static func rgba(_ color: NSColor, alpha: CGFloat) -> String {
            let resolved = resolveSRGB(color)
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 1
            resolved.getRed(&r, green: &g, blue: &b, alpha: &a)
            return String(format: "rgba(%d, %d, %d, %.2f)", Int((clamp(r) * 255).rounded()), Int((clamp(g) * 255).rounded()), Int((clamp(b) * 255).rounded()), clamp(alpha))
        }

        private static func resolveSRGB(_ color: NSColor) -> NSColor {
            if let aqua = NSAppearance(named: .aqua) {
                var resolved: NSColor?
                aqua.performAsCurrentDrawingAppearance {
                    resolved = color.usingColorSpace(.sRGB)
                }
                if let resolved { return resolved }
            }
            return color.usingColorSpace(.sRGB) ?? NSColor(srgbRed: 0, green: 122 / 255, blue: 1, alpha: 1)
        }

        private static func clamp(_ value: CGFloat) -> CGFloat {
            min(1, max(0, value))
        }
    }

    private static var accentOverride: AccentPalette?
    private static var cachedPalette: AccentPalette = {
        registerSystemColorObserver()
        return AccentPalette.systemCurrent()
    }()
    private static var systemObserverRegistered = false

    private static func registerSystemColorObserver() {
        guard !systemObserverRegistered else { return }
        systemObserverRegistered = true
        NotificationCenter.default.addObserver(
            forName: NSColor.systemColorsDidChangeNotification,
            object: nil,
            queue: .main
        ) { _ in
            Task { @MainActor in
                Theme.refreshAccent()
            }
        }
    }

    static var accentPalette: AccentPalette {
        registerSystemColorObserver()
        return accentOverride ?? cachedPalette
    }

    static func refreshAccent() {
        cachedPalette = AccentPalette.systemCurrent()
        NotificationCenter.default.post(name: accentDidChangeNotification, object: nil)
    }

    static func setAccentOverride(_ color: NSColor?) {
        accentOverride = color.map { AccentPalette(baseColor: $0) }
        NotificationCenter.default.post(name: accentDidChangeNotification, object: nil)
    }

    // 实时系统强调色（彻底告别硬编码旧青绿）
    static var accent: NSColor { accentPalette.accent }
    static var accentHover: NSColor { accentPalette.accentHover }
    static var onAccent: NSColor { accentPalette.onAccent }
    static var accentText: NSColor { accentPalette.accentText }
    static var accentSoft: NSColor { accentPalette.accentSoft }
    static var accentSoftHover: NSColor { accentPalette.accentSoftHover }
    static var selected: NSColor { accentPalette.selected }
    static var accentBorder: NSColor { accentPalette.accentBorder }
    static var selection: NSColor { accentPalette.selection }
    static var focus: NSColor { accentPalette.focus }

    // 浅色毛玻璃 3 层材质与语义色
    static let surface = NSColor(srgbRed: 0.98, green: 0.985, blue: 0.992, alpha: 0.96)
    static let surfaceL1 = NSColor(srgbRed: 28 / 255, green: 36 / 255, blue: 48 / 255, alpha: 0.035)
    static let surfaceL2 = NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.62)
    static let surfaceL2Hover = NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.82)
    static let surfaceL2Focus = NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.92)
    static let hover = NSColor(srgbRed: 15 / 255, green: 23 / 255, blue: 42 / 255, alpha: 0.045)
    static var rowSelected: NSColor { accentPalette.accent.withAlphaComponent(0.11) }
    static let shortcutPillFill = NSColor(srgbRed: 15 / 255, green: 23 / 255, blue: 42 / 255, alpha: 0.06)
    static let pressed = NSColor(srgbRed: 28 / 255, green: 36 / 255, blue: 48 / 255, alpha: 0.095)

    static let border = NSColor(srgbRed: 15 / 255, green: 23 / 255, blue: 42 / 255, alpha: 0.08)
    static let borderControl = NSColor(srgbRed: 28 / 255, green: 36 / 255, blue: 48 / 255, alpha: 0.095)
    static let borderStrong = NSColor(srgbRed: 28 / 255, green: 36 / 255, blue: 48 / 255, alpha: 0.15)
    static let windowBorder = NSColor(srgbRed: 15 / 255, green: 23 / 255, blue: 42 / 255, alpha: 0.11)
    static let windowInnerHighlight = NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.72)
    static let glassFrostTint = NSColor(srgbRed: 252 / 255, green: 253 / 255, blue: 255 / 255, alpha: 0.58)
    static let controlShadow = NSColor(srgbRed: 24 / 255, green: 32 / 255, blue: 44 / 255, alpha: 0.06)

    static let ink = NSColor(srgbRed: 29 / 255, green: 35 / 255, blue: 43 / 255, alpha: 1)
    static let secondary = NSColor(srgbRed: 28 / 255, green: 36 / 255, blue: 48 / 255, alpha: 0.58)
    static let tertiary = NSColor(srgbRed: 28 / 255, green: 36 / 255, blue: 48 / 255, alpha: 0.40)

    static let danger = NSColor(srgbRed: 184 / 255, green: 58 / 255, blue: 58 / 255, alpha: 1)
    static let dangerSoft = NSColor(srgbRed: 184 / 255, green: 58 / 255, blue: 58 / 255, alpha: 0.10)
    static let dangerSoftHover = NSColor(srgbRed: 184 / 255, green: 58 / 255, blue: 58 / 255, alpha: 0.17)
    static let dangerBorder = NSColor(srgbRed: 184 / 255, green: 58 / 255, blue: 58 / 255, alpha: 0.26)
    static let warning = NSColor(srgbRed: 138 / 255, green: 106 / 255, blue: 46 / 255, alpha: 1)
    static let warningSoft = NSColor(srgbRed: 196 / 255, green: 150 / 255, blue: 60 / 255, alpha: 0.13)
    static let success = NSColor(srgbRed: 31 / 255, green: 138 / 255, blue: 82 / 255, alpha: 1)

    static func surface(frame: NSRect) -> (container: NSView, content: NSView) {
        let content = NSView(frame: NSRect(origin: .zero, size: frame.size))
        content.autoresizingMask = [.width, .height]
        let container = NSView(frame: frame)
        container.wantsLayer = true
        container.layer?.cornerRadius = Radius.window
        container.layer?.masksToBounds = true
        if #available(macOS 26.0, *) {
            // 使用 .clear 透亮玻璃配合可控冷白雾层，避免 .regular + 高白 tint 变成不透光纯白纸板，
            // 同时给无边框窗口提供均匀圆角 Alpha 以稳定呈现原生悬浮阴影。
            let glass = NSGlassEffectView(frame: content.bounds.insetBy(dx: -4, dy: -4))
            glass.style = .clear
            glass.cornerRadius = Radius.window + 4
            glass.tintColor = NSColor(srgbRed: 252 / 255, green: 253 / 255, blue: 255 / 255, alpha: 0.10)
            glass.autoresizingMask = [.width, .height]
            container.addSubview(glass)

            let frost = NSView(frame: content.bounds)
            frost.identifier = NSUserInterfaceItemIdentifier("qb.glassFrost")
            frost.autoresizingMask = [.width, .height]
            frost.wantsLayer = true
            frost.layer?.backgroundColor = glassFrostTint.cgColor
            container.addSubview(frost)
        } else {
            let material = NSVisualEffectView(frame: content.bounds)
            material.material = .popover
            material.state = .active
            material.blendingMode = .behindWindow
            material.autoresizingMask = [.width, .height]
            container.addSubview(material)
            let tint = NSView(frame: content.bounds)
            tint.identifier = NSUserInterfaceItemIdentifier("qb.glassFrost")
            tint.autoresizingMask = [.width, .height]
            tint.wantsLayer = true
            tint.layer?.backgroundColor = NSColor(srgbRed: 252 / 255, green: 253 / 255, blue: 255 / 255, alpha: 0.42).cgColor
            container.addSubview(tint)
        }
        container.addSubview(content)

        // 内侧 1pt 浅白微高光，不拦截任何鼠标事件。
        let highlight = GlassInnerHighlightView(frame: content.bounds)
        highlight.autoresizingMask = [.width, .height]
        container.addSubview(highlight)

        container.layer?.borderWidth = 1
        container.layer?.borderColor = windowBorder.cgColor
        return (container, content)
    }

    static func label(_ text: String, size: CGFloat = 13, weight: NSFont.Weight = .regular) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: size, weight: weight)
        label.textColor = ink
        return label
    }

    static func button(_ title: String, target: AnyObject?, action: Selector) -> NSButton {
        let button = NSButton(title: title, target: target, action: action)
        button.bezelStyle = .rounded
        return button
    }

    static func stack(_ views: [NSView], vertical: Bool = true, spacing: CGFloat = 12) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.orientation = vertical ? .vertical : .horizontal
        stack.alignment = vertical ? .leading : .centerY
        stack.spacing = spacing
        if !vertical { stack.distribution = .fill }
        return stack
    }
}

@MainActor final class GlassInnerHighlightView: NSView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }
    required init?(coder: NSCoder) { fatalError("不支持归档初始化") }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect: NSRect) {
        let inset = bounds.insetBy(dx: 1, dy: 1)
        guard inset.width > 0, inset.height > 0 else { return }
        let path = NSBezierPath(roundedRect: inset, xRadius: Theme.Radius.window - 1, yRadius: Theme.Radius.window - 1)
        path.lineWidth = 1
        Theme.windowInnerHighlight.setStroke()
        path.stroke()
    }
}

extension NSView {
    func pin(to parent: NSView, inset: CGFloat = 0) {
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            leadingAnchor.constraint(equalTo: parent.leadingAnchor, constant: inset),
            trailingAnchor.constraint(equalTo: parent.trailingAnchor, constant: -inset),
            topAnchor.constraint(equalTo: parent.topAnchor, constant: inset),
            bottomAnchor.constraint(equalTo: parent.bottomAnchor, constant: -inset)
        ])
    }
}
