import AppKit
import QingboxCore

struct PluginCommand: Identifiable {
    let id: String
    let title: String
    let keywords: [String]
    let pluginID: String
    let commandID: String
    let suggestedShortcut: String?
}
struct NativePlugin: Identifiable {
    let id: String
    let name: String
    let version: String
    let builtin: Bool
    var enabled: Bool
    let directory: URL
    let commands: [PluginCommand]
    let permissions: [String]
    let manifest: PluginManifest?
    var error: String? = nil
}
@MainActor final class PluginCatalog {
    private let database: Database
    private let localDirectory: URL
    private let bundledDirectory: URL?
    private var icons:[String:NSImage]=[:]
    private(set) var plugins: [NativePlugin] = []
    var commands: [PluginCommand] { plugins.filter { $0.enabled && $0.error == nil }.flatMap(\.commands) }
    init(database: Database, localDirectory: URL? = nil, bundledDirectory: URL? = nil) {
        self.database = database
        self.localDirectory = localDirectory ?? database.url.deletingLastPathComponent().appendingPathComponent("plugins")
        self.bundledDirectory = bundledDirectory ?? Bundle.main.resourceURL?.appendingPathComponent("plugins")
    }
    func reload() throws {
        icons.removeAll()
        var result: [String:NativePlugin] = [:]
        let originals: [(String,String,[String])] = [("json-tools","格式化编辑器",["json","xml","html","格式化"]),("hosts-switch","Hosts 切换",["hosts","域名"]),("clipboard-history","剪贴板",["clipboard","粘贴"])]
        for (id,name,keywords) in originals {
            result[id] = NativePlugin(id:id,name:name,version:"1.0",builtin:true,enabled:try database.value("plugin_enabled:\(id)") != "false",directory:localDirectory,commands:[PluginCommand(id:"\(id):open",title:name,keywords:keywords,pluginID:id,commandID:"open",suggestedShortcut:id == "clipboard-history" ? "Alt+Shift+V" : nil)],permissions:[],manifest:nil)
        }
        for base in [bundledDirectory,localDirectory].compactMap({$0}) where FileManager.default.fileExists(atPath:base.path) {
            for root in try FileManager.default.contentsOfDirectory(at:base,includingPropertiesForKeys:[.isDirectoryKey,.isSymbolicLinkKey],options:.skipsHiddenFiles).sorted(by:{$0.path < $1.path}) {
                let properties = try root.resourceValues(forKeys:[.isDirectoryKey,.isSymbolicLinkKey])
                guard properties.isDirectory == true, properties.isSymbolicLink != true else { continue }
                do {
                    let m = try PluginManifest.load(from:root)
                    guard !originals.contains(where:{$0.0 == m.id}) else { continue }
                    let commands = m.commands.map { PluginCommand(id:"\(m.id):\($0.id)",title:$0.title,keywords:$0.keywords,pluginID:m.id,commandID:$0.id,suggestedShortcut:$0.suggestedShortcut) }
                    result[m.id] = NativePlugin(id:m.id,name:m.name,version:m.version,builtin:base != localDirectory,enabled:try database.value("plugin_enabled:\(m.id)") != "false",directory:root,commands:commands,permissions:m.permissions,manifest:m)
                } catch {
                    let id = root.lastPathComponent
                    if result[id] == nil { result[id] = NativePlugin(id:id,name:id,version:"",builtin:base != localDirectory,enabled:false,directory:root,commands:[],permissions:[],manifest:nil,error:error.localizedDescription) }
                }
            }
        }
        plugins = result.values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
    func icon(for id:String)->NSImage {
        let pluginID=String(id.split(separator:":",maxSplits:1).first ?? "")
        if let image=icons[pluginID]{return image}
        let custom=plugins.first(where:{$0.id==pluginID}).flatMap{plugin in plugin.manifest?.icon.flatMap{PluginIcon.load(root:plugin.directory,path:$0)}}
        let image=PluginIcon.builtin(pluginID) ?? custom ?? PluginIcon.fallback
        icons[pluginID]=image
        return image
    }
    func setEnabled(_ plugin: NativePlugin, enabled: Bool) throws { try database.set(enabled ? "true" : "false",for:"plugin_enabled:\(plugin.id)"); try reload() }
    func importPlugin(from source: URL) throws {
        let properties = try source.resourceValues(forKeys:[.isDirectoryKey,.isSymbolicLinkKey])
        guard properties.isDirectory == true, properties.isSymbolicLink != true else { throw DataToolError("导入源必须是实际插件目录，不能使用符号链接") }
        let manifest = try PluginManifest.load(from:source)
        guard !["json-tools","hosts-switch","clipboard-history"].contains(manifest.id) else { throw DataToolError("原生内置工具不能被网页插件覆盖") }
        try FileManager.default.createDirectory(at:localDirectory,withIntermediateDirectories:true)
        let target = localDirectory.appendingPathComponent(manifest.id)
        guard !FileManager.default.fileExists(atPath:target.path) else { throw DataToolError("同标识插件已安装，请先移除旧插件") }
        let staging = localDirectory.appendingPathComponent(".导入-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at:staging) }
        try FileManager.default.copyItem(at:source,to:staging)
        _ = try PluginManifest.load(from:staging)
        // 拒绝复制出的全部逃逸链接，不能只检查入口。
        if let files = FileManager.default.enumerator(at:staging,includingPropertiesForKeys:[.isSymbolicLinkKey]) {
            for case let file as URL in files where try file.resourceValues(forKeys:[.isSymbolicLinkKey]).isSymbolicLink == true {
                guard file.resolvingSymlinksInPath().path.hasPrefix(staging.resolvingSymlinksInPath().path + "/") else { throw DataToolError("插件包含指向目录外的符号链接") }
            }
        }
        try FileManager.default.moveItem(at:staging,to:target)
        try reload()
    }
    func removePlugin(_ plugin: NativePlugin) throws {
        let root = localDirectory.resolvingSymlinksInPath().standardizedFileURL
        let path = plugin.directory.resolvingSymlinksInPath().standardizedFileURL
        guard !plugin.builtin, path.deletingLastPathComponent() == root else { throw DataToolError("只能移除用户安装的本地插件") }
        var trashed: NSURL?
        try FileManager.default.trashItem(at:path,resultingItemURL:&trashed)
        try reload()
    }
}
