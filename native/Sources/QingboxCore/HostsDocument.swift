import Foundation
import Darwin

public struct HostsGroup: Codable, Equatable {
    public var id: String
    public var name: String
    public var content: String
    public var enabled: Bool
    public init(id: String, name: String, content: String, enabled: Bool) { self.id = id; self.name = name; self.content = content; self.enabled = enabled }
    public var dictionary: [String:Any] { ["id":id,"name":name,"content":content,"enabled":enabled] }
}
public enum HostsDocument {
    public static let begin = "# >>> QingBox hosts >>>"
    public static let end = "# <<< QingBox hosts <<<"
    public static func managedRange(_ text: String) throws -> Range<String.Index>? {
        var start: String.Index?; var finish: String.Index?
        var cursor = text.startIndex
        while cursor < text.endIndex {
            let next = text.utf8[cursor...].firstIndex(of:10).map { text.utf8.index(after:$0) } ?? text.endIndex
            let line = text[cursor..<next].trimmingCharacters(in: .newlines)
            if line == begin { guard start == nil && finish == nil else { throw DataToolError("系统 hosts 中轻匣管理标记重复或不完整，请先检查文件") }; start = cursor }
            if line == end { guard start != nil && finish == nil else { throw DataToolError("系统 hosts 中轻匣管理标记重复或不完整，请先检查文件") }; finish = next }
            cursor = next
        }
        if let start, let finish { return start..<finish }
        guard start == nil && finish == nil else { throw DataToolError("系统 hosts 中轻匣管理标记不完整，请先检查文件") }
        return nil
    }
    private static func entries(_ text: String, name: String) throws -> [(String,String)] {
        var result: [(String,String)] = []
        for (index,line) in text.components(separatedBy:.newlines).enumerated() {
            guard !line.contains(begin), !line.contains(end) else { throw DataToolError("「\(name)」不能包含轻匣管理标记") }
            let parts = line.split(separator:"#",omittingEmptySubsequences:false)[0].split(whereSeparator: { $0.isWhitespace }).map(String.init)
            if parts.isEmpty { continue }
            var v4 = in_addr(); var v6 = in6_addr()
            let family = parts[0].withCString { inet_pton(AF_INET,$0,&v4) == 1 ? AF_INET : (inet_pton(AF_INET6,$0,&v6) == 1 ? AF_INET6 : 0) }
            guard family != 0 else { throw DataToolError("「\(name)」第 \(index+1) 行不是有效的 IP 地址") }
            guard parts.count >= 2 else { throw DataToolError("「\(name)」第 \(index+1) 行缺少域名") }
            let address = family == AF_INET ? withUnsafeBytes(of:&v4) { Data($0).base64EncodedString() } : withUnsafeBytes(of:&v6) { Data($0).base64EncodedString() }
            for host in parts.dropFirst() {
                guard host.utf8.count <= 253, host.utf8.allSatisfy({ (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || [46,95,45].contains($0) }), host.utf8.contains(where: { (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) }) else { throw DataToolError("「\(name)」第 \(index+1) 行的域名不正确：\(host)") }
                result.append((host.lowercased().replacingOccurrences(of:"\\.+$",with:"",options:.regularExpression) + ":\(family)",address))
            }
        }
        return result
    }
    public static func merge(_ system: String, groups: [HostsGroup]) throws -> String {
        guard groups.count <= 100, groups.reduce(0,{$0+$1.content.utf8.count}) <= 256 * 1024 else { throw DataToolError("分组不能超过 100 个，内容总计不能超过 256 KB") }
        let range = try managedRange(system)
        let offset = range.map { system.distance(from:system.startIndex,to:$0.lowerBound) } ?? 0
        var base = system
        if let range { base.removeSubrange(range) }
        var addresses: [String:(String,String)] = [:]
        for line in base.components(separatedBy:.newlines) { for (host,ip) in (try? entries(line,name:"系统原有内容")) ?? [] { addresses[host] = (ip,"系统原有内容") } }
        var ids = Set<String>(); var block = ""
        for group in groups {
            guard !group.id.isEmpty, group.id.utf8.count <= 64, group.id.utf8.allSatisfy({ (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45 }), ids.insert(group.id).inserted else { throw DataToolError("分组标识不正确或重复") }
            guard !group.name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty, group.name.count <= 60, !group.name.unicodeScalars.contains(where:CharacterSet.controlCharacters.contains), !group.content.contains("\0") else { throw DataToolError("分组名称或内容包含无效字符") }
            if !group.enabled { continue }
            for (host,ip) in try entries(group.content,name:group.name) {
                if let old = addresses[host], old.0 != ip {
                    let domain=host.split(separator:":",maxSplits:1)[0]
                    throw DataToolError("域名 \(domain) 在「\(old.1)」与「\(group.name)」指向不同 IP，未切换")
                }
                addresses[host] = (ip,group.name)
            }
            block += "# 分组：\(group.name.trimmingCharacters(in:.whitespaces))\n" + group.content.replacingOccurrences(of:"[\\r\\n]+$",with:"",options:.regularExpression) + "\n"
        }
        if !block.isEmpty { base.insert(contentsOf:begin + "\n" + block + end + "\n", at:base.index(base.startIndex,offsetBy:offset)) }
        guard base.utf8.count <= 1024 * 1024 else { throw DataToolError("合并后的 hosts 文件不能超过 1 MB") }
        return base
    }
    public static func version(saved: String, system: String) -> String { contentHash(Data("\(saved.utf8.count):\(saved)\(system)".utf8)) }
}
