import AppKit
import QingboxCore

@MainActor final class SearchService {
    private var applications: [SearchEntry] = []
    private let queue = OperationQueue()
    private var operation: FileSearchOperation?
    private var generation: UInt64 = 0
    private let executableURL: URL
    init(executableURL: URL = URL(fileURLWithPath:"/usr/bin/mdfind")) {
        self.executableURL = executableURL
        queue.maxConcurrentOperationCount = 1
        queue.qualityOfService = .userInitiated
    }
    func refreshApplications() {
        Task {
            let result = await Task.detached(priority: .utility) { Self.applicationIndex() }.value
            applications = result
        }
    }
    func search(_ query: String, commands: [SearchEntry], completion: @escaping ([SearchEntry], String?) -> Void) {
        cancel()
        let request = generation
        let trimmed = query.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !trimmed.isEmpty else { completion([],nil); return }
        let immediate = SearchEntry.ranked(commands + applications,query:trimmed)
        completion(immediate,nil)
        let operation = FileSearchOperation(query:trimmed,executableURL:executableURL)
        operation.onResults = { [weak self] paths in
            Task { @MainActor [weak self] in
                guard let self,request == self.generation else { return }
                var seen = Set(immediate.map(\.id))
                let extra = paths.filter { seen.insert($0.id).inserted }
                completion(Array((immediate + extra).prefix(50)),nil)
            }
        }
        self.operation = operation
        queue.addOperation(operation)
    }
    func cancel() {
        generation &+= 1
        operation?.cancel(); operation = nil
        queue.cancelAllOperations()
    }
    deinit { operation?.cancel(); queue.cancelAllOperations() }
    nonisolated private static func applicationIndex() -> [SearchEntry] {
        var result:[SearchEntry] = [], seen=Set<String>()
        let roots = ["/Applications","/System/Applications",NSHomeDirectory()+"/Applications"]
        for path in roots {
            let root = URL(fileURLWithPath:path)
            guard let enumerator=FileManager.default.enumerator(at:root,includingPropertiesForKeys:[.isDirectoryKey],options:[.skipsHiddenFiles,.skipsPackageDescendants]) else { continue }
            while let url=enumerator.nextObject() as? URL {
                if enumerator.level > 3 { enumerator.skipDescendants(); continue }
                guard url.pathExtension == "app",seen.insert(url.path).inserted else { continue }
                let name=FileManager.default.displayName(atPath:url.path).replacingOccurrences(of:".app",with:"")
                result.append(SearchEntry(id:url.path,title:name,subtitle:url.deletingLastPathComponent().path,kind:.application))
            }
        }
        return result
    }
}

private final class FileSearchOperation: Operation, @unchecked Sendable {
    private let query: String
    private let executableURL: URL
    private let lock = NSLock()
    private var process: Process?
    var onResults: (([SearchEntry])->Void)?
    init(query:String,executableURL:URL) { self.query=query;self.executableURL=executableURL }
    override func cancel() { super.cancel(); terminateProcess() }
    private func terminateProcess() {
        lock.lock();defer{lock.unlock()}
        if let process,process.isRunning { process.terminate() }
    }
    override func main() {
        guard !isCancelled else { return }
        let result = files()
        if !isCancelled { onResults?(result) }
    }
    private func files() -> [SearchEntry] {
        let expanded=(query as NSString).expandingTildeInPath
        if query.hasPrefix("/") || query.hasPrefix("~/") {
            let path=query.hasSuffix("/") ? expanded : (expanded as NSString).deletingLastPathComponent
            let prefix=query.hasSuffix("/") ? "" : (expanded as NSString).lastPathComponent
            guard let urls=FileManager.default.enumerator(at:URL(fileURLWithPath:path),includingPropertiesForKeys:[.isDirectoryKey],options:[.skipsHiddenFiles,.skipsSubdirectoryDescendants]) else { return [] }
            var result:[SearchEntry]=[]
            while !isCancelled,result.count < 50,let url=urls.nextObject() as? URL {
                if prefix.isEmpty || url.lastPathComponent.localizedStandardContains(prefix) { result.append(Self.entry(url)) }
            }
            return result
        }
        let process=Process(),pipe=Pipe()
        process.executableURL=executableURL
        process.arguments=["-0","-name",query];process.standardOutput=pipe;process.standardError=FileHandle.nullDevice
        // 与取消共用锁，避免取消发生在启动前却留下一个无人持有的索引进程。
        lock.lock()
        guard !isCancelled else { lock.unlock();return [] }
        self.process=process
        do { try process.run() } catch { self.process=nil;lock.unlock();return [] }
        lock.unlock()
        let timeout=DispatchWorkItem { [weak self] in self?.terminateProcess() }
        DispatchQueue.global(qos:.utility).asyncAfter(deadline:.now()+3,execute:timeout)
        defer {
            timeout.cancel();terminateProcess();process.waitUntilExit()
            try? pipe.fileHandleForReading.close()
            lock.lock();self.process=nil;lock.unlock()
        }
        var pending=Data(),result:[SearchEntry]=[]
        // 每次只读取一小块；够50条就结束进程，避免先收集整个Spotlight输出。
        while !isCancelled,result.count < 50 {
            guard let data=try? pipe.fileHandleForReading.read(upToCount:16*1024),!data.isEmpty else { break }
            pending.append(data)
            while result.count < 50,let end=pending.firstIndex(of:0) {
                let path=String(decoding:pending[..<end],as:UTF8.self)
                pending.removeSubrange(...end)
                if !path.isEmpty { result.append(Self.entry(URL(fileURLWithPath:path))) }
            }
        }
        return result
    }
    private static func entry(_ url:URL)->SearchEntry {
        let isDirectory=(try? url.resourceValues(forKeys:[.isDirectoryKey]).isDirectory) == true
        let kind:SearchEntry.Kind=url.pathExtension=="app" ? .application : isDirectory ? .directory : .file
        return SearchEntry(id:url.path,title:FileManager.default.displayName(atPath:url.path),subtitle:url.deletingLastPathComponent().path,kind:kind)
    }
}
