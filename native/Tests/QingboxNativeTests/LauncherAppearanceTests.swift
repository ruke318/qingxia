import AppKit
import Testing
@testable import QingboxNative

@Suite(.serialized) @MainActor struct LauncherAppearanceTests {
    @Test("浅色毛玻璃 L0 壳体：16pt 圆角、透亮清玻璃与白雾层、内高光、1pt 外描边与真实窗口阴影")
    func lightGlassSurface() throws {
        _ = NSApplication.shared
        let surface = Theme.surface(frame: NSRect(x: 0, y: 0, width: 900, height: 64))
        #expect(surface.container.layer?.cornerRadius == 16)
        #expect(surface.container.layer?.masksToBounds == true)
        #expect(surface.container.layer?.borderWidth == 1)
        #expect(surface.container.subviews.contains { $0 is GlassInnerHighlightView })
        let frost = try #require(surface.container.subviews.first { $0.identifier?.rawValue == "qb.glassFrost" })
        #expect(frost.frame == surface.container.bounds)

        if #available(macOS 26.0, *) {
            let glass = try #require(surface.container.subviews.first { $0 is NSGlassEffectView } as? NSGlassEffectView)
            #expect(glass.style == .clear)
            #expect(glass.frame == NSRect(x: -4, y: -4, width: 908, height: 72))
            #expect(glass.cornerRadius == 20)
            #expect(abs((glass.tintColor?.alphaComponent ?? 0) - 0.10) < 0.01)
            surface.container.frame.size = NSSize(width: 900, height: 670)
            #expect(glass.frame == NSRect(x: -4, y: -4, width: 908, height: 678))
            #expect(frost.frame == NSRect(x: 0, y: 0, width: 900, height: 670))
        }
        #expect(surface.content.frame == surface.container.bounds)

        let launcher = LauncherController()
        defer { launcher.hide(); launcher.panel.close() }
        #expect(launcher.panel.hasShadow == true)
        #expect(launcher.panel.appearance?.name == .aqua)
    }
}
