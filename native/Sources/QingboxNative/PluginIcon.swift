import AppKit
import QingboxCore

@MainActor enum PluginIcon {
    private static var assets:[String:NSImage]=[:]
    static var fallback:NSImage { asset("fallback",directory:"PluginIcons") ?? NSImage(size:NSSize(width:32,height:32)) }
    static func builtin(_ id:String)->NSImage? {
        guard ["json-tools","hosts-switch","clipboard-history"].contains(id) else{return nil}
        return asset(id,directory:"PluginIcons")
    }
    static func settings(_ id:String)->NSImage {
        asset(id,directory:"SettingsIcons") ?? asset("plugins",directory:"SettingsIcons") ?? fallback
    }
    static func load(root:URL,path:String)->NSImage? {
        guard let url=try? PluginManifest.resolveAsset(root:root,path:path),["svg","png","jpg","jpeg","webp"].contains(url.pathExtension.lowercased()),
              let file=try? FileHandle(forReadingFrom:url) else{return nil}
        defer{try? file.close()}
        guard let bytes=try? file.read(upToCount:256*1024+1),bytes.count<=256*1024,
              let image=NSImage(data:bytes),image.isValid else{return nil}
        return image
    }
    private static func asset(_ name:String,directory:String)->NSImage? {
        let key="\(directory)/\(name)"
        if let image=assets[key]{return image}
        // 分发应用只读随包资源，避免缺失图标触发 SwiftPM 资源包的致命错误。
        let packaged=Bundle.main.resourceURL?.appendingPathComponent(directory).appendingPathComponent(name+".svg")
        let url:URL?
        if Bundle.main.bundleURL.pathExtension=="app"{url=packaged}
        else{url=packaged.flatMap{FileManager.default.fileExists(atPath:$0.path) ? $0:nil} ?? Bundle.module.url(forResource:name,withExtension:"svg",subdirectory:directory)}
        guard let url,let image=NSImage(contentsOf:url),image.isValid else{return nil}
        assets[key]=image
        return image
    }
}
