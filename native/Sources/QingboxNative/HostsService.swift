import AppKit
import Darwin
import QingboxCore

@MainActor final class HostsService {
    private let database: Database
    private let systemURL: URL
    private let applyHosts:(@Sendable (Data)throws->String)?
    private var saving = false
    init(database: Database, systemURL: URL = URL(fileURLWithPath:"/private/etc/hosts"),applyHosts:(@Sendable (Data)throws->String)?=nil) { self.database = database; self.systemURL = systemURL;self.applyHosts=applyHosts }
    private func readSystem() throws -> String {
        let file = try FileHandle(forReadingFrom:systemURL); defer { try? file.close() }
        let bytes = try file.read(upToCount:1024*1024+1) ?? Data()
        guard bytes.count <= 1024*1024, let text = String(data:bytes,encoding:.utf8) else { throw DataToolError("hosts 文件须为 1 MB 以内的 UTF-8 文本") }
        return text
    }
    func snapshot() throws -> [String:Any] {
        guard !saving else { throw DataToolError("正在应用 Hosts，请稍后再试") }
        return try currentSnapshot()
    }
    private func currentSnapshot() throws -> [String:Any] {
        let system = try readSystem()
        if let pending = try database.value("hosts:pending") {
            guard let data = pending.data(using:.utf8), let value = try JSONSerialization.jsonObject(with:data) as? [String:Any], let groups = value["groups"], let hash = value["after_hash"] as? String else { throw DataToolError("Hosts 待完成记录损坏") }
            try database.transaction {
                if contentHash(Data(system.utf8)) == hash { try database.set(String(decoding:JSONSerialization.data(withJSONObject:groups),as:UTF8.self),for:"hosts:groups") }
                try database.set(nil,for:"hosts:pending")
            }
        }
        let saved = try database.value("hosts:groups") ?? "[]"
        let groups = try JSONDecoder().decode([HostsGroup].self,from:Data(saved.utf8))
        return ["groups":groups.map(\.dictionary),"systemHosts":system,"version":HostsDocument.version(saved:saved,system:system),"synced":(try? HostsDocument.merge(system,groups:groups)) == system,"notice":NSNull()]
    }
    func save(groups: [[String:Any]], version: String) async throws -> [String:Any] {
        guard !saving else { throw DataToolError("正在应用 Hosts，请勿重复操作") }
        saving = true; defer { saving = false }
        guard groups.allSatisfy({ Set($0.keys) == Set(["id","name","content","enabled"]) }) else { throw DataToolError("分组字段不正确") }
        let groupData = try JSONSerialization.data(withJSONObject:groups)
        let next = try JSONDecoder().decode([HostsGroup].self,from:groupData)
        let before = try currentSnapshot()
        guard before["version"] as? String == version else { throw DataToolError("系统 hosts 或分组已发生变化，请刷新后再保存；本次未写入") }
        let system = before["systemHosts"] as! String
        let old = try JSONDecoder().decode([HostsGroup].self,from:JSONSerialization.data(withJSONObject:before["groups"]!))
        let merged = try HostsDocument.merge(system,groups:next)
        let desired = old.filter(\.enabled) == next.filter(\.enabled) ? system : merged
        let pending: [String:Any] = ["groups":groups,"after_hash":contentHash(Data(desired.utf8))]
        try database.set(String(decoding:JSONSerialization.data(withJSONObject:pending),as:UTF8.self),for:"hosts:pending")
        var notice = "分组已保存"
        if desired != system {
            guard systemURL.path == "/private/etc/hosts" || applyHosts != nil else { try database.set(nil,for:"hosts:pending"); throw DataToolError("测试文件不允许调用系统写入助手") }
            let payload = try JSONSerialization.data(withJSONObject:["groups":groups,"expected_hash":contentHash(Data(system.utf8))])
            let apply=applyHosts ?? Self.applyUsingInstalledHelper
            do { notice = try await Task.detached { try apply(payload) }.value }
            catch {
                let current = try currentSnapshot()
                guard current["systemHosts"] as? String == desired else { throw error }
                notice = "Hosts 已写入，请检查系统内容"
            }
        }
        var after = try currentSnapshot()
        let committed = try JSONDecoder().decode([HostsGroup].self,from:JSONSerialization.data(withJSONObject:after["groups"]!))
        guard committed == next else { throw DataToolError("保存期间系统 hosts 已发生变化，请刷新后重试；分组状态未提交") }
        after["notice"] = notice; return after
    }
    private nonisolated static func applyUsingInstalledHelper(_ payload: Data) throws -> String {
        let helper = "/Library/PrivilegedHelperTools/local.qingbox.hosts-helper"
        var metadata = stat()
        guard lstat(helper,&metadata) == 0, metadata.st_uid == 0, metadata.st_mode & S_IFMT == S_IFREG, metadata.st_mode & 0o022 == 0 else { throw DataToolError("未找到安全的 Hosts 写入助手。请先打开旧版轻匣，切换一次分组并完成系统授权，再返回原生版重试。原生版不会自动覆盖助手或扩大免密权限。") }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("qingbox-hosts-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        defer { try? FileManager.default.removeItem(at:root) }
        let request = root.appendingPathComponent("request.json")
        guard FileManager.default.createFile(atPath:request.path,contents:payload,attributes:[.posixPermissions:0o600]) else { throw DataToolError("无法保存 Hosts 写入请求") }
        let process = Process(); process.executableURL = URL(fileURLWithPath:"/usr/bin/sudo")
        process.arguments = ["-n",helper,"--qingbox-apply-hosts",request.path]
        let output = Pipe(); let errors = Pipe(); process.standardOutput = output; process.standardError = errors
        try process.run()
        let result = output.fileHandleForReading.readDataToEndOfFile()
        let failure = errors.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw DataToolError("Hosts 写入未完成：\(String(decoding:failure,as:UTF8.self).trimmingCharacters(in:.whitespacesAndNewlines))。若免密规则尚未授权，请在旧版轻匣切换一次分组完成授权后重试。") }
        let notice = try JSONSerialization.jsonObject(with:result,options:.fragmentsAllowed)
        return notice as? String ?? "已应用，原 hosts 已自动备份"
    }
}
