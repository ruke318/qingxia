import Foundation
import Darwin
import Testing
@testable import QingboxNative

@Suite(.serialized) @MainActor struct SearchServiceTests {
    private func fixture() throws -> URL {
        let root=FileManager.default.temporaryDirectory.appendingPathComponent("轻匣搜索测试-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
        let source=#"""
        #!/usr/bin/python3
        import os,signal,sys,time
        from pathlib import Path
        root=Path(__file__).parent
        query=sys.argv[-1]
        def stop(*args):
            (root/(query+'.stopped')).touch()
            os._exit(0)
        signal.signal(signal.SIGTERM,stop)
        (root/(query+'.started')).write_text(str(os.getpid()))
        if query=='大量':
            for index in range(50000):
                os.write(sys.stdout.fileno(),(str(root/('结果'+str(index)))+'\0').encode())
        time.sleep(2)
        (root/(query+'.finished')).touch()
        """#
        let script=root.appendingPathComponent("索引测试.py")
        try Data(source.utf8).write(to:script)
        try FileManager.default.setAttributes([.posixPermissions:0o755],ofItemAtPath:script.path)
        return root
    }
    private func cleanup(_ root:URL) {
        for file in (try? FileManager.default.contentsOfDirectory(at:root,includingPropertiesForKeys:nil)) ?? [] where file.pathExtension == "started" {
            let name=file.deletingPathExtension().lastPathComponent
            if !exists(root,name+".stopped"),!exists(root,name+".finished"),let text=try? String(contentsOf:file,encoding:.utf8),let pid=Int32(text) {kill(pid,SIGTERM)}
        }
        try? FileManager.default.removeItem(at:root)
    }
    private func wait(_ predicate:()->Bool) async throws -> Bool {
        for _ in 0..<50 {if predicate(){return true};try await Task.sleep(for:.milliseconds(20))}
        return predicate()
    }
    private func exists(_ root:URL,_ name:String)->Bool {FileManager.default.fileExists(atPath:root.appendingPathComponent(name).path)}

    @Test("替换查询和隐藏会终止旧索引进程") func cancellation() async throws {
        let root=try fixture();defer{cleanup(root)}
        let service=SearchService(executableURL:root.appendingPathComponent("索引测试.py"))
        service.search("第一",commands:[]){_,_ in}
        #expect(try await wait{exists(root,"第一.started")})
        service.search("第二",commands:[]){_,_ in}
        #expect(try await wait{exists(root,"第一.stopped")})
        #expect(try await wait{exists(root,"第二.started")})
        service.cancel()
        #expect(try await wait{exists(root,"第二.stopped")})
    }

    @Test("达到50条结果后立即结束索引而不读取全部输出") func outputBound() async throws {
        let root=try fixture();defer{cleanup(root)}
        let service=SearchService(executableURL:root.appendingPathComponent("索引测试.py"))
        var received=0
        service.search("大量",commands:[]){items,_ in if !items.isEmpty{received=items.count}}
        #expect(try await wait{received == 50})
        #expect(try await wait{exists(root,"大量.stopped")})
        service.cancel()
    }

    @Test("释放搜索服务会停止当前进程") func release() async throws {
        let root=try fixture();defer{cleanup(root)}
        var service:SearchService?=SearchService(executableURL:root.appendingPathComponent("索引测试.py"))
        weak var released:SearchService?
        released=service
        service?.search("释放",commands:[]){_,_ in}
        #expect(try await wait{exists(root,"释放.started")})
        service=nil
        #expect(released == nil)
        #expect(try await wait{exists(root,"释放.stopped")})
    }

    @Test("目录补全只列当前层并限制50条") func directory() async throws {
        let root=try fixture();defer{cleanup(root)}
        let child=root.appendingPathComponent("子目录")
        try FileManager.default.createDirectory(at:child,withIntermediateDirectories:true)
        try Data().write(to:child.appendingPathComponent("不应列出"))
        for index in 0..<70 {try Data().write(to:root.appendingPathComponent("条目\(index)"))}
        let service=SearchService()
        var paths:[String]=[]
        service.search(root.path+"/",commands:[]){items,_ in paths=items.map(\.id)}
        #expect(try await wait{paths.count == 50})
        #expect(paths.allSatisfy{URL(fileURLWithPath:$0).deletingLastPathComponent().resolvingSymlinksInPath().path == root.resolvingSymlinksInPath().path})
        service.cancel()
    }

}
