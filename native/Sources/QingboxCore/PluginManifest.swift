import Foundation

public struct PluginManifest: Codable, Sendable {
    public struct Command: Codable, Sendable {
        public let id: String
        public let title: String
        public let keywords: [String]
        public let suggestedShortcut: String?
    }
    public let id: String
    public let name: String
    public let version: String
    public let apiVersion: Int
    public let entry: String
    public let icon: String?
    public let commands: [Command]
    public let permissions: [String]

    public static func load(from root: URL) throws -> PluginManifest {
        let file = try FileHandle(forReadingFrom:resolveAsset(root:root,path:"manifest.json"))
        defer { try? file.close() }
        let data = try file.read(upToCount:65537) ?? Data()
        guard data.count <= 65536 else { throw DataToolError("插件描述文件不能超过 64 KB") }
        let manifest: PluginManifest
        do { manifest = try JSONDecoder().decode(Self.self,from:data) }
        catch { throw DataToolError("插件描述文件字段缺失或格式不正确") }
        guard validID(manifest.id), !manifest.name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty, !manifest.version.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty, manifest.apiVersion == 1 else { throw DataToolError("插件标识、名称、版本或接口版本不正确") }
        guard (1...20).contains(manifest.commands.count), Set(manifest.commands.map(\.id)).count == manifest.commands.count, manifest.commands.allSatisfy({ validID($0.id) && !$0.title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && $0.keywords.allSatisfy { !$0.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty } }) else { throw DataToolError("插件需要 1 至 20 个标识唯一且内容有效的命令") }
        let supported: Set<String> = ["clipboard.readText","clipboard.writeText","clipboard.history","hosts.read","hosts.write"]
        guard manifest.permissions.allSatisfy(supported.contains) else { throw DataToolError("插件声明了不支持的权限") }
        _ = try resolveAsset(root:root,path:manifest.entry)
        if let icon = manifest.icon {
            let url = try resolveAsset(root:root,path:icon)
            guard ["svg","png","jpg","jpeg","webp"].contains(url.pathExtension.lowercased()), (try url.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? Int.max) <= 256*1024 else { throw DataToolError("插件图标格式不正确或超过 256 KB") }
        }
        return manifest
    }
    public func allows(method: String) -> Bool {
        switch method {
        case "clipboard.readText","clipboard.writeText": return permissions.contains(method)
        case "clipboard.list","clipboard.copy": return permissions.contains("clipboard.history")
        case "hosts.get": return permissions.contains("hosts.read")
        case "hosts.save": return permissions.contains("hosts.write")
        case "view.ready","view.back","view.hide","view.drag","storage.get","storage.set","shortcuts.get","shortcuts.set": return true
        default: return false
        }
    }
    public static func resolveAsset(root: URL, path: String) throws -> URL {
        // 解码一次；残留百分号也拒绝，避免浏览器和文件层二次解码产生歧义。
        guard let decoded = path.removingPercentEncoding, !decoded.isEmpty, !decoded.contains("%"), !decoded.contains("\0"), !decoded.contains("\\"), !decoded.hasPrefix("/"), !decoded.contains(":"), !decoded.split(separator:"/",omittingEmptySubsequences:false).contains("..") else { throw DataToolError("插件资源必须使用不含越界内容的相对路径") }
        let canonical = root.resolvingSymlinksInPath().standardizedFileURL
        var directory: ObjCBool = false
        guard FileManager.default.fileExists(atPath:canonical.path,isDirectory:&directory), directory.boolValue else { throw DataToolError("插件目录不存在") }
        let result = canonical.appendingPathComponent(decoded).resolvingSymlinksInPath().standardizedFileURL
        guard result.path.hasPrefix(canonical.path + "/"), FileManager.default.fileExists(atPath:result.path,isDirectory:&directory), !directory.boolValue else { throw DataToolError("插件资源不存在或真实路径超出插件目录") }
        return result
    }
    private static func validID(_ value: String) -> Bool { (1...64).contains(value.utf8.count) && value.utf8.allSatisfy { (97...122).contains($0) || (48...57).contains($0) || $0 == 45 } }
}
