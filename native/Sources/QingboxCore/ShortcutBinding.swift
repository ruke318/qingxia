import Foundation

public struct ShortcutBinding: Equatable, Hashable {
    public let keyCode: UInt32
    public let modifiers: UInt32
    public let text: String
    public static let command: UInt32 = 1 << 8
    public static let shift: UInt32 = 1 << 9
    public static let option: UInt32 = 1 << 11
    public static let control: UInt32 = 1 << 12
    public static let keys: [String: UInt32] = [
        "A":0,"S":1,"D":2,"F":3,"H":4,"G":5,"Z":6,"X":7,"C":8,"V":9,"B":11,
        "Q":12,"W":13,"E":14,"R":15,"Y":16,"T":17,"1":18,"2":19,"3":20,"4":21,
        "6":22,"5":23,"9":25,"7":26,"8":28,"0":29,"O":31,"U":32,"I":34,"P":35,
        "L":37,"J":38,"K":40,"N":45,"M":46,
        "Equal":24,"Minus":27,"BracketRight":30,"BracketLeft":33,"Quote":39,"Semicolon":41,
        "Backslash":42,"Comma":43,"Slash":44,"Period":47,"Backquote":50,"Enter":36,"Tab":48,"Space":49,
        "Backspace":51,"Escape":53,"ArrowLeft":123,"ArrowRight":124,"ArrowDown":125,"ArrowUp":126,
        "Delete":117,"Home":115,"End":119,"PageUp":116,"PageDown":121,"Insert":114,
        "NumpadDecimal":65,"NumpadMultiply":67,"NumpadAdd":69,"NumLock":71,"NumpadDivide":75,
        "NumpadEnter":76,"NumpadSubtract":78,"NumpadEqual":81,"Numpad0":82,"Numpad1":83,
        "Numpad2":84,"Numpad3":85,"Numpad4":86,"Numpad5":87,"Numpad6":88,"Numpad7":89,"Numpad8":91,"Numpad9":92,
        "F13":105,"F14":107,"F15":113,"F16":106,"F17":64,"F18":79,"F19":80,"F20":90,
        "F1":122,"F2":120,"F3":99,"F4":118,"F5":96,"F6":97,"F7":98,"F8":100,"F9":101,"F10":109,"F11":103,"F12":111
    ]
    public init(_ value: String) throws {
        let parts = value.split(separator: "+").map{String($0).trimmingCharacters(in:.whitespaces)}
        guard let key = parts.last else { throw NativeError("快捷键不能为空") }
        var flags: UInt32 = 0
        for part in parts.dropLast() {
            switch part.lowercased() {
            case "super", "command", "cmd", "meta": flags |= Self.command
            case "alt", "option": flags |= Self.option
            case "control", "ctrl": flags |= Self.control
            case "shift": flags |= Self.shift
            default: throw NativeError("无法识别快捷键修饰键：\(part)")
            }
        }
        var normalized = key.count == 1 ? key.uppercased() : key
        if normalized.hasPrefix("Key"),normalized.count==4{normalized=String(normalized.suffix(1)).uppercased()}
        if normalized.hasPrefix("Digit"),normalized.count==6{normalized=String(normalized.suffix(1))}
        normalized=["Left":"ArrowLeft","Right":"ArrowRight","Up":"ArrowUp","Down":"ArrowDown","Return":"Enter" ][normalized] ?? normalized
        guard let code = Self.keys[normalized], flags & (Self.command | Self.option | Self.control) != 0 else {
            throw NativeError("快捷键需要包含 ⌘、⌥ 或 ⌃，且使用受支持的按键")
        }
        keyCode = code; modifiers = flags
        var names: [String] = []
        for (mask, name) in [(Self.command,"Super"),(Self.control,"Control"),(Self.option,"Alt"),(Self.shift,"Shift")] where flags & mask != 0 { names.append(name) }
        names.append(normalized); text = names.joined(separator: "+")
    }
    public static func ==(lhs: Self, rhs: Self) -> Bool { lhs.keyCode == rhs.keyCode && lhs.modifiers == rhs.modifiers }
    public func hash(into hasher: inout Hasher) { hasher.combine(keyCode); hasher.combine(modifiers) }
    public var display: String {
        let labels=["Super":"⌘","Control":"⌃","Alt":"⌥","Shift":"⇧","Space":"空格","Enter":"↩","Tab":"⇥","Backspace":"⌫","Delete":"⌦","Escape":"Esc","ArrowUp":"↑","ArrowDown":"↓","ArrowLeft":"←","ArrowRight":"→","Slash":"/","Backslash":"\\","Comma":",","Period":".","Semicolon":";","Quote":"'","Backquote":"`","Minus":"-","Equal":"=","BracketLeft":"[","BracketRight":"]"]
        return text.split(separator:"+").map{labels[String($0)] ?? String($0).replacingOccurrences(of:"Numpad",with:"小键盘 ")}.joined(separator:" ")
    }
    public static func settingKey(_ id: String) -> String {
        switch id {
        case "launcher": return "launcher_shortcut"
        case "fullscreen": return "fullscreen_shortcut"
        case "screenshot": return "screenshot_shortcut"
        case "recording": return "recording_shortcut"
        default: return "plugin_shortcut:\(id)"
        }
    }
}

public struct NativeError: LocalizedError {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}
