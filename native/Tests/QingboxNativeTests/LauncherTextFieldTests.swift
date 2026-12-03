import AppKit
import Testing
@testable import QingboxNative

@Suite(.serialized) @MainActor struct LauncherTextFieldTests {
    @Test("搜索文字与占位文字无边框且垂直居中") func 搜索框居中() throws {
        _ = NSApplication.shared
        let field=LauncherTextField(frame:NSRect(x:0,y:0,width:600,height:60))
        field.font = .systemFont(ofSize:18);field.stringValue="轻匣 Ag";field.placeholderString="搜索插件、应用、文件或目录…"
        #expect(!field.isBezeled);#expect(!field.isBordered);#expect(!field.drawsBackground);#expect(field.focusRingType == .none)
        let cell=try #require(field.cell as? LauncherTextFieldCell)
        let rect=cell.drawingRect(forBounds:field.bounds)
        #expect(abs(rect.midY-field.bounds.midY)<0.5);#expect(rect.height<30)
        field.stringValue=""
        let placeholder=cell.drawingRect(forBounds:field.bounds)
        #expect(abs(placeholder.midY-field.bounds.midY)<0.5)
    }
}
