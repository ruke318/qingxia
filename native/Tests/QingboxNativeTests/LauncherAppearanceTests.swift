import AppKit
import Testing
@testable import QingboxNative

@Suite(.serialized) @MainActor struct LauncherAppearanceTests {
    @Test("旧版玻璃外扩后四角裁切，缩放窗口不留下直角底脚") func 旧版玻璃容器() throws {
        _ = NSApplication.shared
        let surface=Theme.surface(frame:NSRect(x:0,y:0,width:900,height:60))
        #expect(surface.container.layer?.cornerRadius == 18)
        #expect(surface.container.layer?.masksToBounds == true)
        if #available(macOS 26.0, *) {
            let glass=try #require(surface.container.subviews.first{$0 is NSGlassEffectView} as? NSGlassEffectView)
            #expect(glass.frame == NSRect(x:-4,y:-4,width:908,height:68))
            #expect(glass.cornerRadius == 22)
            surface.container.frame.size=NSSize(width:1100,height:670)
            #expect(glass.frame == NSRect(x:-4,y:-4,width:1108,height:678))
        }
        #expect(surface.content.frame == surface.container.bounds)
        let launcher=LauncherController()
        #expect(!launcher.panel.hasShadow)
        launcher.hide()
    }
}
