import AppKit
import Carbon
import QingboxCore

@MainActor final class ShortcutManager {
    private var references: [String: EventHotKeyRef] = [:]
    private var identifiers: [UInt32: String] = [:]
    private var handler: EventHandlerRef?
    private var next: UInt32 = 1
    private var activeCommands=Set<String>()
    var onTrigger: ((String) -> Void)?
    let database: Database
    var values: [String: String] = [:]
    var errors: [String: String] = [:]
    var recording = false
    var onRecorded:((String)->Void)?
    var onChange:((String,String?)->Void)?
    init(database: Database) {
        self.database = database
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, data -> OSStatus in
            guard let data, let event else { return noErr }
            var identifier = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &identifier)
            guard status == noErr else { return status }
            let manager = Unmanaged<ShortcutManager>.fromOpaque(data).takeUnretainedValue()
            DispatchQueue.main.async {
                guard let command=manager.identifiers[identifier.id] else{return}
                if manager.recording{if let value=manager.values[command]{manager.onRecorded?(value)}}else{manager.onTrigger?(command)}
            }
            return noErr
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }
    func savedValue(_ id:String)->String?{
        let saved=try? database.value(ShortcutBinding.settingKey(id))
        return saved ?? (id=="launcher" ? "Alt+Space":id=="fullscreen" ? "Super+Control+F":nil)
    }
    func load(commandIDs: [String]) {
        activeCommands=Set(commandIDs)
        for id in ["launcher", "fullscreen", "screenshot", "recording"] + commandIDs {
            do {
                let saved = try database.value(ShortcutBinding.settingKey(id))
                let fallback = id == "launcher" ? "Alt+Space" : id == "fullscreen" ? "Super+Control+F" : nil
                if let value = saved ?? fallback, !value.isEmpty { try register(id, value: value) }
            } catch { errors[id] = error.localizedDescription }
        }
    }
    func register(_ id: String, value: String) throws {
        let binding = try ShortcutBinding(value)
        if let current = values[id], (try? ShortcutBinding(current)) == binding { return }
        for (other, text) in values where other != id {
            if (try? ShortcutBinding(text)) == binding { throw NativeError("快捷键已被“\(other)”使用") }
        }
        if id == "fullscreen" { values[id] = binding.text; errors[id]=nil; return }
        var hotkey: EventHotKeyRef?
        let code = next; next += 1
        let status = RegisterEventHotKey(binding.keyCode, binding.modifiers, EventHotKeyID(signature: 0x51424F58, id: code), GetApplicationEventTarget(), 0, &hotkey)
        guard status == noErr, let hotkey else { throw NativeError("快捷键无法注册，可能已被其他应用占用") }
        if let previous = references.removeValue(forKey: id) { UnregisterEventHotKey(previous) }
        identifiers = identifiers.filter { $0.value != id }; identifiers[code] = id
        references[id] = hotkey; values[id] = binding.text; errors[id] = nil
    }
    func save(_ id: String, value: String?) throws {
        guard !id.contains(":") || activeCommands.contains(id) else{throw NativeError("插件已停用，不能修改快捷键")}
        if ["launcher","fullscreen"].contains(id),value==nil || value?.isEmpty==true{throw NativeError("这一项不能清除，可以恢复默认")}
        let old = values[id]
        if let value, !value.isEmpty { try register(id, value: value) }
        else { if let reference = references.removeValue(forKey: id) { UnregisterEventHotKey(reference) }; values[id] = nil; identifiers = identifiers.filter { $0.value != id } }
        do {
            // 原库以缺失键表示已清除的插件快捷键，主入口清除不提供此操作。
            try database.set(value, for: ShortcutBinding.settingKey(id))
            onChange?(id,values[id])
        } catch {
            if let old { try? register(id, value: old) }
            else{if let reference=references.removeValue(forKey:id){UnregisterEventHotKey(reference)};values[id]=nil;identifiers=identifiers.filter{$0.value != id}}
            throw error
        }
    }
    func reload(commandIDs: [String]) {
        for reference in references.values { UnregisterEventHotKey(reference) }
        references.removeAll();identifiers.removeAll();values.removeAll();errors.removeAll()
        load(commandIDs:commandIDs)
    }
    func stop() {
        for reference in references.values { UnregisterEventHotKey(reference) }
        references.removeAll(); identifiers.removeAll()
        if let handler { RemoveEventHandler(handler); self.handler = nil }
    }
    static func eventText(_ event: NSEvent) -> String? {
        guard let key = ShortcutBinding.keys.first(where: { $0.value == event.keyCode })?.key else { return nil }
        var parts: [String] = []
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        for (mask, name) in [(NSEvent.ModifierFlags.command,"Super"),(.control,"Control"),(.option,"Alt"),(.shift,"Shift")] where flags.contains(mask) { parts.append(name) }
        parts.append(key); return try? ShortcutBinding(parts.joined(separator: "+")).text
    }
}
