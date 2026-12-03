import Testing
@testable import QingboxCore

@Suite struct ShortcutFormatterTests {
    @Test func test组合键规范化与真实冲突() throws {
        #expect(try ShortcutBinding("Shift+Alt+X") == ShortcutBinding("Alt+Shift+X"))
        #expect(try ShortcutBinding("Control+X") != ShortcutBinding("Super+X"))
        #expect(throws:(any Error).self) { try ShortcutBinding("Shift+A") }
        #expect(throws:(any Error).self) { try ShortcutBinding("Alt+Unknown") }
    }
    @Test("旧版标点方向及物理键名完整迁移") func 旧版按键迁移() throws {
        for key in ["Slash","Backslash","Comma","Period","Semicolon","Quote","Backquote","Minus","Equal","BracketLeft","BracketRight","ArrowUp","ArrowDown","ArrowLeft","ArrowRight","Delete","PageUp","PageDown","Home","End","Numpad0","NumpadEnter","F20"]{#expect(try ShortcutBinding("Alt+"+key).text == "Alt+"+key)}
        #expect(try ShortcutBinding("Alt+Up") == ShortcutBinding("Alt+ArrowUp"))
        #expect(try ShortcutBinding("Meta+KeyA") == ShortcutBinding("Super+A"))
        #expect(try ShortcutBinding(" Alt + Digit1 ").text == "Alt+1")
        #expect(try ShortcutBinding("Alt+Slash").display == "⌥ /")
    }
    @Test func test原数据库快捷键键名保持一致() {
        #expect(ShortcutBinding.settingKey("launcher") ==  "launcher_shortcut")
        #expect(ShortcutBinding.settingKey("hosts-switch:open") ==  "plugin_shortcut:hosts-switch:open")
    }
    @Test func test格式化保留大整数与字符串内容() throws {
        let raw = #"{"id":900719925474099312345,"s":"a  b \" c","list":[true,null]}"#
        let pretty = try TextFormatter.json(raw)
        #expect(pretty.contains("900719925474099312345"))
        #expect(pretty.contains(#"a  b \" c"#))
        #expect(try TextFormatter.json(pretty, compact: true) ==  raw)
    }
    @Test func test拒绝不完整JSON() { #expect(throws:(any Error).self) { try TextFormatter.json("{bad") } }
}
