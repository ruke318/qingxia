import Foundation
import Testing
@testable import QingboxCore

@Suite struct PluginManifestTests {
    func fixture() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
        try Data("页面".utf8).write(to:root.appendingPathComponent("index.html"))
        try Data(#"{"id":"example","name":"示例","version":"1","apiVersion":1,"entry":"index.html","commands":[{"id":"open","title":"打开","keywords":["示例"]}],"permissions":["clipboard.readText"]}"#.utf8).write(to:root.appendingPathComponent("manifest.json"))
        return root
    }
    @Test("旧版清单与敏感权限兼容") func permissions() throws {
        let root = try fixture(); defer { try? FileManager.default.removeItem(at:root) }
        let manifest = try PluginManifest.load(from:root)
        #expect(manifest.id == "example")
        #expect(manifest.allows(method:"clipboard.readText"))
        #expect(!manifest.allows(method:"clipboard.writeText"))
        #expect(!manifest.allows(method:"clipboard.list"))
        #expect(manifest.allows(method:"storage.get"))
        #expect(!manifest.allows(method:"arbitrary"))
    }
    @Test("拒绝编码越界、空字符、绝对路径和符号链接逃逸") func paths() throws {
        let root = try fixture(); defer { try? FileManager.default.removeItem(at:root) }
        for path in ["../etc/hosts","%2e%2e/etc/hosts","%252e%252e/etc/hosts","/etc/hosts","index.html%00","a\\..\\index.html"] {
            #expect(throws:(any Error).self) { try PluginManifest.resolveAsset(root:root,path:path) }
        }
        try FileManager.default.createSymbolicLink(at:root.appendingPathComponent("escape"),withDestinationURL:URL(fileURLWithPath:"/etc/hosts"))
        #expect(throws:(any Error).self) { try PluginManifest.resolveAsset(root:root,path:"escape") }
        #expect(try PluginManifest.resolveAsset(root:root,path:"index.html").lastPathComponent == "index.html")
    }
    @Test("超大描述和重复命令被拒绝") func invalidManifest() throws {
        let root = try fixture(); defer { try? FileManager.default.removeItem(at:root) }
        let url = root.appendingPathComponent("manifest.json")
        let data = try Data(contentsOf:url)
        var object = try JSONSerialization.jsonObject(with:data) as! [String:Any]
        let commands = object["commands"] as! [[String:Any]]
        object["commands"] = commands + commands
        try JSONSerialization.data(withJSONObject:object).write(to:url)
        #expect(throws:(any Error).self) { try PluginManifest.load(from:root) }
        try Data(repeating:32,count:65537).write(to:url)
        #expect(throws:(any Error).self) { try PluginManifest.load(from:root) }
    }
}
