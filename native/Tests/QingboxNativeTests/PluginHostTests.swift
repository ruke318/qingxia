import AppKit
import Foundation
import WebKit
import Testing
import QingboxCore
@testable import QingboxNative

@Suite(.serialized) @MainActor struct PluginHostTests {
    @Test("目录识别旧插件、持久化停用且保留草稿") func catalog() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:root) }
        let database = try Database(url:root.appendingPathComponent("qingbox.sqlite3"))
        let source = root.appendingPathComponent("源")
        try FileManager.default.createDirectory(at:source,withIntermediateDirectories:true)
        try Data("<html></html>".utf8).write(to:source.appendingPathComponent("index.html"))
        try Data(#"{"id":"crypto-tools","name":"编码工具","version":"1","apiVersion":1,"entry":"index.html","commands":[{"id":"encode","title":"编码","keywords":[]}],"permissions":[]}"#.utf8).write(to:source.appendingPathComponent("manifest.json"))
        let catalog = PluginCatalog(database:database,bundledDirectory:root.appendingPathComponent("空"))
        try catalog.importPlugin(from:source)
        let plugin = try #require(catalog.plugins.first { $0.id == "crypto-tools" })
        #expect(FileManager.default.fileExists(atPath:source.path))
        #expect(catalog.commands.contains { $0.id == "crypto-tools:encode" })
        try database.setPluginValue("草稿",pluginID:plugin.id,key:"draft")
        try catalog.setEnabled(plugin,enabled:false)
        #expect(!catalog.commands.contains { $0.pluginID == plugin.id })
        #expect(try database.value("plugin_enabled:crypto-tools") == "false")
        #expect(try database.pluginValue(pluginID:plugin.id,key:"draft") as? String == "草稿")
        #expect(catalog.plugins.filter(\.builtin).count == 3)
        let hosts = HostsService(database:database)
        let controller = PluginHostController(plugin:plugin,command:plugin.commands[0],database:database,clipboard:ClipboardService(database:database),hosts:hosts)
        #expect(!controller.hasWebView)
        controller.close(); controller.close()
        #expect(!controller.hasWebView)
        #expect(!controller.hasActiveToken)
    }
    @Test("本地与随包网页完成真实握手，注释伪头不能绕过主题和安全策略", arguments:[false,true]) func webLifecycle(bundled: Bool) async throws {
        _ = NSApplication.shared
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:root) }
        let database = try Database(url:root.appendingPathComponent("qingbox.sqlite3"))
        let source = root.appendingPathComponent("插件")
        try FileManager.default.createDirectory(at:source,withIntermediateDirectories:true)
        let script = """
        addEventListener('message',e=>{if(e.source!==parent||e.data.qingbox!=='init')return;const p=e.ports[0];
        p.onmessage=m=>{if(m.data.event==='view.shown')p.postMessage({id:4,method:'storage.set',params:{key:'event',value:true}});
        if(m.data.id===3&&!m.data.ok)p.postMessage({id:5,method:'storage.set',params:{key:'denied',value:m.data.error.code}})};
        p.postMessage({id:1,method:'storage.set',params:{key:'handshake',value:{embedded:parent!==window,protocol:e.data.protocol,command:e.data.command,theme:e.data.theme,accent:getComputedStyle(document.documentElement).getPropertyValue('--qb-accent').trim()}}});
        addEventListener('securitypolicyviolation',v=>{if(v.violatedDirective==='connect-src')p.postMessage({id:6,method:'storage.set',params:{key:'csp',value:true}})});fetch('data:text/plain,blocked').catch(()=>{});
        p.postMessage({id:2,method:'view.ready',params:{}});p.postMessage({id:3,method:'clipboard.writeText',params:{text:'禁止写入'}})})
        """
        let html = #"<!doctype html><!-- <head> 注释中的伪头 --><html><head data-fixture="真实头"></head><body><script type="module" crossorigin src="./bridge.js"></script></body></html>"#
        try Data(script.utf8).write(to:source.appendingPathComponent("bridge.js"))
        try Data(html.utf8).write(to:source.appendingPathComponent("index.html"))
        try Data(#"{"id":"probe","name":"测试插件","version":"1","apiVersion":1,"entry":"index.html","commands":[{"id":"open","title":"打开","keywords":[]}],"permissions":[]}"#.utf8).write(to:source.appendingPathComponent("manifest.json"))
        let bundledRoot = root.appendingPathComponent("随包")
        let catalog = PluginCatalog(database:database,bundledDirectory:bundled ? bundledRoot:root.appendingPathComponent("空"))
        if bundled {
            try FileManager.default.createDirectory(at:bundledRoot,withIntermediateDirectories:true)
            try FileManager.default.copyItem(at:source,to:bundledRoot.appendingPathComponent("probe"))
            try catalog.reload()
        } else { try catalog.importPlugin(from:source) }
        let plugin = try #require(catalog.plugins.first { $0.id == "probe" })
        #expect(plugin.builtin == bundled)
        #expect(plugin.manifest != nil)
        let controller = PluginHostController(plugin:plugin,command:plugin.commands[0],database:database,clipboard:ClipboardService(database:database),hosts:HostsService(database:database))
        _ = controller.view
        #expect(controller.hasWebView)
        weak var web = controller.view.subviews.first as? WKWebView
        defer { web = nil; controller.close() }
        #expect(web?.configuration.websiteDataStore.isPersistent == false)
        for _ in 0..<400 {
            if try database.pluginValue(pluginID:"probe",key:"denied") != nil && database.pluginValue(pluginID:"probe",key:"csp") != nil { break }
            try await Task.sleep(for:.milliseconds(20))
        }
        let handshake = try #require(database.pluginValue(pluginID:"probe",key:"handshake") as? [String:Any])
        #expect(handshake["embedded"] as? Bool == true)
        #expect(handshake["protocol"] as? Int == 1)
        #expect(handshake["command"] as? String == "open")
        #expect(handshake["accent"] as? String == "#3f7f63")
        #expect(try database.pluginValue(pluginID:"probe",key:"csp") as? Bool == true)
        #expect(["light","dark"].contains(handshake["theme"] as? String ?? ""))
        #expect(try database.pluginValue(pluginID:"probe",key:"event") as? Bool == true)
        #expect(try database.pluginValue(pluginID:"probe",key:"denied") as? String == "permission_denied")
        let replacement = PluginHostController(plugin:plugin,command:plugin.commands[0],database:database,clipboard:ClipboardService(database:database),hosts:HostsService(database:database))
        _ = replacement.view
        #expect(!controller.hasWebView && !controller.hasActiveToken)
        replacement.close()
        #expect(!replacement.hasWebView && !replacement.hasActiveToken)
        controller.close()
        #expect(!controller.hasWebView && !controller.hasActiveToken)
        for _ in 0..<100 where web != nil { try await Task.sleep(for:.milliseconds(20)) }
        #expect(web == nil)
        await #expect(throws:(any Error).self) { try await controller.call(method:"storage.get",params:["key":"handshake"]) }
    }

    @Test("SVG 入口同样受到响应头安全策略保护") func svgPolicy() async throws {
        _ = NSApplication.shared
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:root) }
        let database = try Database(url:root.appendingPathComponent("qingbox.sqlite3"))
        let source = root.appendingPathComponent("插件")
        try FileManager.default.createDirectory(at:source,withIntermediateDirectories:true)
        let svg = #"""
        <svg xmlns="http://www.w3.org/2000/svg"><script><![CDATA[
        addEventListener('message',e=>{if(e.source!==parent||e.data.qingbox!=='init')return;const p=e.ports[0];addEventListener('securitypolicyviolation',v=>{if(v.violatedDirective==='connect-src')p.postMessage({id:1,method:'storage.set',params:{key:'svg-csp',value:true}})});fetch('data:text/plain,blocked').catch(()=>{})})
        ]]></script></svg>
        """#
        try Data(svg.utf8).write(to:source.appendingPathComponent("index.svg"))
        try Data(#"{"id":"svg-probe","name":"矢量测试","version":"1","apiVersion":1,"entry":"index.svg","commands":[{"id":"open","title":"打开","keywords":[]}],"permissions":[]}"#.utf8).write(to:source.appendingPathComponent("manifest.json"))
        let catalog = PluginCatalog(database:database,bundledDirectory:root.appendingPathComponent("空"))
        try catalog.importPlugin(from:source)
        let plugin = try #require(catalog.plugins.first { $0.id == "svg-probe" })
        let controller = PluginHostController(plugin:plugin,command:plugin.commands[0],database:database,clipboard:ClipboardService(database:database),hosts:HostsService(database:database))
        defer { controller.close() }
        _ = controller.view
        for _ in 0..<400 {
            if try database.pluginValue(pluginID:plugin.id,key:"svg-csp") != nil { break }
            try await Task.sleep(for:.milliseconds(20))
        }
        #expect(try database.pluginValue(pluginID:plugin.id,key:"svg-csp") as? Bool == true)
    }

}
