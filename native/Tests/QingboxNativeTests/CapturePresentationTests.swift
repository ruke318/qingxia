import AppKit
import Testing
@testable import QingboxNative

@MainActor private final class CaptureKeyChanges:NSObject,NSWindowDelegate {
    var windows:[NSWindow]=[]
    func windowDidBecomeKey(_ notification:Notification){if let window=notification.object as? NSWindow{windows.append(window)}}
}

@Suite(.serialized) @MainActor struct CapturePresentationTests {
    @Test("截图覆盖窗固定在全部空间并禁用出现与关闭动画")
    func overlayBehavior() {
        _ = NSApplication.shared
        let panel=CapturePanel(frame:CGRect(x:0,y:0,width:100,height:100));defer{panel.close()}
        #expect(panel.collectionBehavior.contains(.canJoinAllSpaces))
        #expect(panel.collectionBehavior.contains(.stationary))
        #expect(panel.collectionBehavior.contains(.ignoresCycle))
        #expect(!panel.collectionBehavior.contains(.moveToActiveSpace))
        #expect(panel.animationBehavior == .none)
        #expect(panel.level == .screenSaver)
    }
    @Test("双屏覆盖窗只向鼠标所在屏幕交接一次键盘焦点",arguments:[CGPoint(x:50,y:50),CGPoint(x:250,y:50),CGPoint(x:-50,y:-50)])
    func singleFocus(_ mouse:CGPoint) {
        _ = NSApplication.shared
        let panels=[CapturePanel(frame:CGRect(x:0,y:0,width:100,height:100)),CapturePanel(frame:CGRect(x:200,y:0,width:100,height:100))]
        let changes=CaptureKeyChanges()
        for panel in panels{panel.alphaValue=0;panel.delegate=changes;panel.contentView=NSView(frame:CGRect(x:0,y:0,width:100,height:100))}
        defer{for panel in panels{panel.delegate=nil;panel.orderOut(nil);panel.close()}}
        CaptureCoordinator.presentPanels(panels,mouseLocation:mouse)
        let expected=panels.first{$0.frame.contains(mouse)} ?? panels[0]
        #expect(changes.windows.count == 1)
        #expect(changes.windows.first === expected)
        #expect(expected.isKeyWindow)
    }
}
