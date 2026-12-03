import AppKit
import CryptoKit
import Foundation
import Testing
import WebKit
import QingboxCore
@testable import QingboxNative

// 专门验收本机已安装产物：显式设置 QINGBOX_TEST_INSTALLED_PLUGINS=1 并按套件筛选运行。
// 默认回归不依赖用户插件目录，也不与其他宿主生命周期测试争用进程内的活动实例。
@Suite(.serialized, .enabled(if:ProcessInfo.processInfo.environment["QINGBOX_TEST_INSTALLED_PLUGINS"] == "1"))
@MainActor struct InstalledPluginTests {
    private static let pluginIDs = ["crypto-tools", "qr-tools", "timestamp-tools"]

    @MainActor private struct Environment {
        let root: URL
        let database: Database
        let catalog: PluginCatalog

        init() throws {
            root = FileManager.default.temporaryDirectory.appendingPathComponent("轻匣已安装插件验收-\(UUID().uuidString)")
            database = try Database(url:root.appendingPathComponent("验收.sqlite3"))
            let installed = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/local.qingbox.desktop.swift-preview/plugins")
            let copies = root.appendingPathComponent("plugins")
            try FileManager.default.createDirectory(at:copies,withIntermediateDirectories:true)
            for id in InstalledPluginTests.pluginIDs {
                let source = installed.appendingPathComponent(id)
                let target = copies.appendingPathComponent(id)
                try FileManager.default.copyItem(at:source,to:target)
                // 确认测试使用全部实际安装文件的原始字节，既不重建插件，也不改写入口或安全策略。
                let files = try #require(FileManager.default.enumerator(at:source,includingPropertiesForKeys:[.isRegularFileKey]))
                var count = 0
                for case let file as URL in files where try file.resourceValues(forKeys:[.isRegularFileKey]).isRegularFile == true {
                    let relative = String(file.path.dropFirst(source.path.count + 1))
                    let original = try Data(contentsOf:file)
                    let copy = try Data(contentsOf:target.appendingPathComponent(relative))
                    #expect(SHA256.hash(data:original) == SHA256.hash(data:copy))
                    count += 1
                }
                #expect(count >= 5)
            }
            catalog = PluginCatalog(database:database,localDirectory:copies,bundledDirectory:root.appendingPathComponent("无随包插件"))
            try catalog.reload()
            for id in InstalledPluginTests.pluginIDs {
                let plugin = try #require(catalog.plugins.first { $0.id == id })
                #expect(plugin.enabled && !plugin.builtin && plugin.error == nil)
                #expect(plugin.manifest != nil && !plugin.commands.isEmpty)
                print("已安装插件产物：\(plugin.id) \(plugin.version)，\(plugin.commands.count) 条命令")
            }
        }

        func controller(_ id: String, command: String? = nil) throws -> PluginHostController {
            let plugin = try #require(catalog.plugins.first { $0.id == id })
            let selected = try #require(plugin.commands.first { command == nil || $0.commandID == command })
            return PluginHostController(plugin:plugin,command:selected,database:database,clipboard:ClipboardService(database:database),hosts:HostsService(database:database))
        }

        func remove() { try? FileManager.default.removeItem(at:root) }
    }

    @MainActor private struct PasteboardSnapshot {
        let items: [[NSPasteboard.PasteboardType:Data]]
        init() {
            items = (NSPasteboard.general.pasteboardItems ?? []).map { item in
                Dictionary(uniqueKeysWithValues:item.types.compactMap { type in item.data(forType:type).map { (type,$0) } })
            }
        }
        func restore() {
            NSPasteboard.general.clearContents()
            let restored = items.map { values in
                let item = NSPasteboardItem()
                for (type,data) in values { item.setData(data,forType:type) }
                return item
            }
            if !restored.isEmpty { #expect(NSPasteboard.general.writeObjects(restored)) }
            #expect(PasteboardSnapshot().items == items,"测试结束后没有完整还原剪贴板原始类型和数据")
        }
    }

    private func execute(_ id: String, script: String, expectedCases: Int, clipboard: String) async throws {
        _ = NSApplication.shared
        let original = PasteboardSnapshot()
        defer { original.restore() }
        let environment = try Environment()
        defer { environment.remove() }
        let controller = try environment.controller(id)
        #expect(!controller.hasWebView)
        _ = controller.view
        let web = try #require(controller.view.subviews.first as? WKWebView)
        #expect(!web.configuration.websiteDataStore.isPersistent)
        // 使用专用非激活测试面板，并显式允许未激活的 WebKit 页面继续调度。
        web.configuration.preferences.inactiveSchedulingPolicy = .none
        #expect(web.configuration.preferences.inactiveSchedulingPolicy == .none)
        // 首次让出主线程或请求窗口显示前安装脚本，确保捕获子框架最初的真实握手。
        web.configuration.userContentController.addUserScript(WKUserScript(source:Self.harness(script),injectionTime:.atDocumentStart,forMainFrameOnly:false))
        defer { controller.close() }
        let window = NSPanel(contentRect:NSRect(x:100,y:100,width:900,height:610),styleMask:[.titled,.nonactivatingPanel],backing:.buffered,defer:false)
        window.title = "轻匣已安装插件组件验收"
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.contentView = controller.view
        window.orderFrontRegardless()
        defer { window.close() }
        controller.view.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        NSApp.updateWindows()
        #expect(window.isVisible)
        #expect(web.window === window && web.frame.width > 0 && web.frame.height > 0)
        print("真实 WK 容器 \(id)：窗口可见=\(window.isVisible)，WK尺寸=\(web.frame)，遮挡状态=\(window.occlusionState.rawValue)，无遮挡可见=\(window.occlusionState.contains(.visible))")
        var result: [String:Any]?
        let deadline = ContinuousClock.now + .seconds(100)
        var previousProgress = ""
        while ContinuousClock.now < deadline {
            if let progress = try environment.database.pluginValue(pluginID:id,key:"__installed.progress") as? String, progress != previousProgress {
                print("真实 WK 进度 \(id)：\(progress)")
                previousProgress = progress
            }
            if let value = try environment.database.pluginValue(pluginID:id,key:"__installed.result") as? [String:Any] { result = value; break }
            try await Task.sleep(for:.milliseconds(25))
        }
        if result == nil, let partial = try environment.database.pluginValue(pluginID:id,key:"__installed.partial") {
            print("真实 WK 超时前已完成结果 \(id)：\(partial)")
        }
        let report = try #require(result,"真实插件在 100 秒内没有通过宿主存储桥提交验收结果；最后进度：\(previousProgress)")
        print("真实 WK 完成容器 \(id)：WK尺寸=\(web.frame)，遮挡状态=\(window.occlusionState.rawValue)，无遮挡可见=\(window.occlusionState.contains(.visible))")
        print("真实 WK 验收结果 \(id)：\(String(decoding:try JSONSerialization.data(withJSONObject:report,options:[.prettyPrinted,.sortedKeys]),as:UTF8.self))")
        #expect(report["fatal"] == nil)
        #expect(report["embedded"] as? Bool == true)
        #expect(report["shown"] as? Bool == true)
        #expect(report["protocol"] as? Int == 1)
        #expect(report["origin"] as? String == "null")
        let cases = try #require(report["cases"] as? [[String:Any]])
        #expect(cases.count == expectedCases)
        for item in cases {
            #expect(item["ok"] as? Bool == true,"\(id)：\(item["name"] ?? "未知用例")：\(item["error"] ?? "")")
        }
        #expect(NSPasteboard.general.string(forType:.string) == clipboard)
        #expect(try environment.database.pluginValue(pluginID:id,key:"__installed.roundtrip") as? String == "隔离存储往返")
        controller.close()
        #expect(!controller.hasActiveToken && !controller.hasWebView)
    }

    @Test("真实安装编码插件：URL、Base64、SHA256、AES 与四类非对称算法")
    func crypto() async throws {
        try await execute("crypto-tools",script:Self.cryptoScript,expectedCases:9,clipboard:Data("轻匣真实编码插件验收".utf8).base64EncodedString())
    }

    @Test("真实安装二维码插件：生成图片、粘贴识别、持久化与系统复制")
    func qr() async throws {
        try await execute("qr-tools",script:Self.qrScript,expectedCases:4,clipboard:"真实二维码：你好 👋 https://example.com/?a=1")
    }

    @Test("真实安装时间戳插件：UTC 秒毫秒、日期解析与系统复制")
    func timestamp() async throws {
        try await execute("timestamp-tools",script:Self.timestampScript,expectedCases:4,clipboard:"2024-09-28 02:25:09")
    }

    @Test("全部真实安装插件多轮打开关闭，惰性创建并回收 WK 实例")
    func releasedWebViews() async throws {
        _ = NSApplication.shared
        let environment = try Environment()
        defer { environment.remove() }
        for round in 1...3 {
            for id in Self.pluginIDs {
                let controller = try environment.controller(id,command:id == "crypto-tools" ? ["hash","symmetric","asymmetric"][round - 1] : nil)
                #expect(!controller.hasWebView)
                _ = controller.view
                weak var released = controller.view.subviews.first as? WKWebView
                try #require(released != nil)
                released?.configuration.userContentController.addUserScript(WKUserScript(source:Self.harness("await until(()=>shown,'等待真实插件就绪');"),injectionTime:.atDocumentStart,forMainFrameOnly:false))
                let readyDeadline = ContinuousClock.now + .seconds(15)
                var report: [String:Any]?
                while ContinuousClock.now < readyDeadline {
                    if let value = try environment.database.pluginValue(pluginID:id,key:"__installed.result") as? [String:Any] { report = value; break }
                    try await Task.sleep(for:.milliseconds(20))
                }
                #expect(report?["shown"] as? Bool == true,"第 \(round) 轮 \(id) 未完成真实握手")
                try environment.database.setPluginValue(NSNull(),pluginID:id,key:"__installed.result")
                controller.close(); controller.close()
                #expect(!controller.hasWebView && !controller.hasActiveToken)
                let releaseDeadline = ContinuousClock.now + .seconds(5)
                while released != nil && ContinuousClock.now < releaseDeadline { try await Task.sleep(for:.milliseconds(20)) }
                #expect(released == nil,"第 \(round) 轮 \(id) 关闭后 WKWebView 未释放")
                print("WK 释放验收：第 \(round) 轮 \(id)，弱引用为空=\(released == nil)")
                released = nil
            }
        }
    }

    private static func harness(_ body: String) -> String {
        #"""
        (()=>{
          if(window===top)return;
          let port, shown=false, next=1000000, waits=0, longestWait=0;
          const pending=new Map(), cases=[], calls=[], errors=[];
          const post=MessagePort.prototype.postMessage;
          MessagePort.prototype.postMessage=function(data,...rest){if(data&&data.id<1000000&&data.method)calls.push({method:data.method,params:data.params});return post.call(this,data,...rest)};
          addEventListener('error',e=>errors.push(e.message));
          const pause=(ms=20)=>new Promise(r=>setTimeout(r,ms));
          const assert=(ok,text)=>{if(!ok)throw Error(text)};
          async function until(check,text,timeout=6500){const end=Date.now()+timeout;while(!check()){if(Date.now()>end)throw Error(text+'；页面状态：'+(document.querySelector('.status-message')?.textContent||document.querySelector('[role="status"]')?.textContent||'')+'；脚本错误：'+errors.join('|'));const before=Date.now();await pause();waits++;longestWait=Math.max(longestWait,Date.now()-before)}}
          function rpc(method,params={}){return new Promise((resolve,reject)=>{const id=++next;const timeout=setTimeout(()=>{pending.delete(id);reject(Error('宿主端口响应超时：'+method))},5000);pending.set(id,{resolve,reject,timeout});port.postMessage({id,method,params})})}
          async function scenario(name,run){await rpc('storage.set',{key:'__installed.progress',value:'开始：'+name});const started=Date.now();try{await run();cases.push({name,ok:true,ms:Date.now()-started})}catch(e){cases.push({name,ok:false,error:String(e),ms:Date.now()-started})}await rpc('storage.set',{key:'__installed.partial',value:cases});await rpc('storage.set',{key:'__installed.progress',value:'完成：'+name+'；耗时 '+(Date.now()-started)+' 毫秒'})}
          const field=(panel,label)=>document.querySelector(`[data-tab="${panel}"] [aria-label="${label}"]`);
          const panel=id=>document.querySelector(`[data-tab="${id}"]`);
          const output=(id,label)=>field(id,label)?.textContent||'';
          function type(element,value){assert(element,'找不到输入框');const proto=element.tagName==='TEXTAREA'?HTMLTextAreaElement.prototype:HTMLInputElement.prototype;Object.getOwnPropertyDescriptor(proto,'value').set.call(element,value);element.dispatchEvent(new Event('input',{bubbles:true}))}
          async function choose(id,label,value){const element=field(id,label);assert(element,'找不到选择框：'+label);Object.getOwnPropertyDescriptor(HTMLSelectElement.prototype,'value').set.call(element,value);element.dispatchEvent(new Event('change',{bubbles:true}));await pause()}
          async function radio(id,group,label){const element=[...field(id,group).querySelectorAll('[role="radio"]')].find(e=>e.textContent===label);assert(element,'找不到选项：'+label);element.click();await pause()}
          async function tab(id){const labels={encode:'编码',hash:'哈希',symmetric:'对称加密',asymmetric:'非对称加密'};const element=[...document.querySelectorAll('[role="tab"]')].find(e=>e.textContent.startsWith(labels[id]));assert(element,'找不到分页：'+id);element.click();await until(()=>panel(id)&&!panel(id).hidden,'分页切换失败：'+id)}
          async function paste(id,text){await rpc('clipboard.writeText',{text});const element=[...panel(id).querySelectorAll('button')].find(e=>e.textContent==='粘贴');assert(element,'找不到粘贴按钮');element.click();await pause(70)}
          const result=(id,label)=>panel(id)?.querySelector(`[aria-label="复制 ${label}"] .result-value`)?.textContent||'';
          addEventListener('message',async event=>{
            if(port||event.source!==parent||event.data?.qingbox!=='init'||!event.ports[0])return;
            port=event.ports[0];
            port.addEventListener('message',e=>{const d=e.data;if(d.event==='view.shown')shown=true;const p=pending.get(d.id);if(p){clearTimeout(p.timeout);pending.delete(d.id);d.ok?p.resolve(d.result):p.reject(Error(d.error?.message||'宿主调用失败'))}});port.start();
            const report={embedded:parent!==window,protocol:event.data.protocol,command:event.data.command,origin:self.origin,cases};
            try{
              await rpc('storage.set',{key:'__installed.roundtrip',value:'隔离存储往返'});
              assert(await rpc('storage.get',{key:'__installed.roundtrip'})==='隔离存储往返','隔离存储桥往返失败');
              await until(()=>shown,'实际已安装插件没有发出 view.ready');
        """# + body + #"""
            }catch(e){report.fatal=String(e)}
            report.shown=shown;report.errors=errors;report.visibility=document.visibilityState;report.focused=document.hasFocus();report.waits=waits;report.longestWait=longestWait;
            await rpc('storage.set',{key:'__installed.result',value:report});
          });
        })();
        """#
    }

    private static let cryptoScript = #"""
      await until(()=>document.querySelector('.tab-bar'),'实际编码工具未挂载');
      await scenario('Base64 中文编码及解码',async()=>{
        await tab('encode');await paste('encode','中文 a+b/?');
        await until(()=>output('encode','编码结果')==='5Lit5paHIGErYi8/','Base64 编码不正确');
        await radio('encode','编码或解码','解码');await paste('encode','5Lit5paHIGErYi8/');
        await until(()=>output('encode','编码结果')==='中文 a+b/?','Base64 解码不正确');
      });
      await scenario('URL 组件编码及解码',async()=>{
        await radio('encode','编码或解码','编码');await choose('encode','结果格式','component');await paste('encode','中文 a+b/?');
        const expected='%E4%B8%AD%E6%96%87%20a%2Bb%2F%3F';
        await until(()=>output('encode','编码结果')===expected,'URL 编码不正确');
        await radio('encode','编码或解码','解码');await paste('encode',expected);
        await until(()=>output('encode','编码结果')==='中文 a+b/?','URL 解码不正确');
      });
      await scenario('SHA-256 已知向量',async()=>{
        await tab('hash');await paste('hash','abc');
        await until(()=>result('hash','SHA-256')==='ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad','SHA256 与标准向量不一致');
      });
      await scenario('AES-128-CBC NIST 向量及解密往返',async()=>{
        await tab('symmetric');
        for(const label of ['密钥格式','IV 格式','输入格式','输出格式'])await choose('symmetric',label,'hex');
        await choose('symmetric','填充','none');
        type(field('symmetric','密钥'),'2b7e151628aed2a6abf7158809cf4f3c');await pause();
        type(field('symmetric','IV'),'000102030405060708090a0b0c0d0e0f');await pause();
        await paste('symmetric','6bc1bee22e409f96e93d7e117393172a');
        const cipher='7649abac8119b246cee98e9b12e9197d';
        await until(()=>output('symmetric','加解密结果')===cipher,'AES NIST 密文不一致');
        await radio('symmetric','加密或解密','解密');await paste('symmetric',cipher);
        await until(()=>output('symmetric','加解密结果')==='6bc1bee22e409f96e93d7e117393172a','AES 解密未还原明文');
      });
      await tab('asymmetric');
      for(const algorithm of ['Ed25519','ECDSA','SM2','RSA'])await scenario(algorithm+' 生成密钥、签名及正负验签',async()=>{
        await radio('asymmetric','算法',algorithm);
        const generate=[...panel('asymmetric').querySelectorAll('button')].find(e=>e.textContent==='生成密钥对');assert(generate,'缺少生成按钮');generate.click();
        await until(()=>field('asymmetric','私钥')?.value&&field('asymmetric','公钥')?.value,algorithm+' 真实随机密钥生成失败',60000);
        await radio('asymmetric','操作','签名');
        type(field('asymmetric','消息'),'轻匣真实 WK 签名验收');await pause();
        panel('asymmetric').querySelector('.primary-button').click();
        await until(()=>result('asymmetric','签名').length>0,algorithm+' 签名失败');const signature=result('asymmetric','签名');
        await radio('asymmetric','操作','验签');type(field('asymmetric','签名'),signature);await pause();panel('asymmetric').querySelector('.primary-button').click();
        await until(()=>panel('asymmetric').querySelector('.verify-result.valid'),algorithm+' 验签没有通过');
        type(field('asymmetric','消息'),'篡改后的消息');await pause();panel('asymmetric').querySelector('.primary-button').click();
        await until(()=>panel('asymmetric').querySelector('.verify-result:not(.valid)'),algorithm+' 篡改后仍未拒绝');
        const draft=await rpc('storage.get',{key:'draft.asymmetric'});
        assert(!JSON.stringify(draft).includes(field('asymmetric','私钥').value),'私钥泄漏到草稿');
      });
      await scenario('真实剪贴板和草稿持久化',async()=>{
        await tab('encode');await radio('encode','编码或解码','编码');await choose('encode','结果格式','base64');await paste('encode','轻匣真实编码插件验收');
        await until(()=>calls.some(c=>c.method==='storage.set'&&c.params.key==='draft.encode'&&c.params.value.input==='轻匣真实编码插件验收'),'草稿没有经真实桥写入');
        const draft=await rpc('storage.get',{key:'draft.encode'});assert(draft.input==='轻匣真实编码插件验收','保存草稿与实际输入不同');
        assert(calls.some(c=>c.method==='clipboard.readText'),'插件没有使用实际剪贴板读取桥');
        const encoded=output('encode','编码结果');assert(encoded,'缺少待复制的实际计算结果');
        const copy=[...panel('encode').querySelectorAll('button')].find(e=>e.textContent==='复制结果');assert(copy,'找不到复制结果按钮');copy.click();
        await until(()=>calls.some(c=>c.method==='clipboard.writeText'&&c.params.text===encoded),'编码插件没有经真实宿主复制计算结果');
        await until(()=>document.querySelector('.status-message')?.textContent.includes('已复制'),'编码插件未收到真实复制成功响应');
      });
    """#

    private static let qrScript = #"""
      const text='真实二维码：你好 👋 https://example.com/?a=1';
      await until(()=>document.querySelector('textarea'),'真实二维码插件未挂载');
      const input=document.querySelector('textarea');let svg;
      await scenario('实际 bundle 输入生成 SVG 并经宿主存储保存',async()=>{
        type(input,text);await until(()=>document.querySelector('.qr-card svg'),'实际 bundle 没有生成二维码');
        svg=new XMLSerializer().serializeToString(document.querySelector('.qr-card svg'));
        assert(svg.includes('<path'),'生成二维码缺少真实图案');
        await until(()=>calls.some(c=>c.method==='storage.set'&&c.params.key==='text'&&c.params.value===text),'二维码内容没有持久化');
        assert(await rpc('storage.get',{key:'text'})===text,'存储读回不一致');
      });
      await scenario('生成 SVG 转 PNG 后真实图片识别往返',async()=>{
        assert(svg,'生成阶段没有提供 SVG');
        const image=new Image();image.src='data:image/svg+xml;base64,'+btoa(svg);
        await new Promise((resolve,reject)=>{image.onload=resolve;image.onerror=()=>reject(Error('无法读取实际生成的 SVG'))});
        const canvas=document.createElement('canvas');canvas.width=600;canvas.height=600;
        const context=canvas.getContext('2d');context.fillStyle='#fff';context.fillRect(0,0,600,600);context.drawImage(image,20,20,560,560);
        const blob=await new Promise((resolve,reject)=>canvas.toBlob(value=>value?resolve(value):reject(Error('生成 PNG 失败')),'image/png'));
        type(input,'待替换内容');await pause();
        const data=new DataTransfer();data.items.add(new File([blob],'实际生成二维码.png',{type:'image/png'}));
        input.dispatchEvent(new ClipboardEvent('paste',{bubbles:true,cancelable:true,clipboardData:data}));
        await until(()=>input.value===text&&document.querySelector('.status')?.textContent.includes('已识别'),'PNG 图片识别未还原生成内容',10000);
      });
      await scenario('无二维码图片得到明确识别失败提示',async()=>{
        const canvas=document.createElement('canvas');canvas.width=100;canvas.height=100;canvas.getContext('2d').fillRect(0,0,100,100);
        const blob=await new Promise(resolve=>canvas.toBlob(resolve,'image/png'));
        const data=new DataTransfer();data.items.add(new File([blob],'无二维码.png',{type:'image/png'}));
        input.dispatchEvent(new ClipboardEvent('paste',{bubbles:true,cancelable:true,clipboardData:data}));
        await until(()=>document.querySelector('.status')?.textContent.includes('没有识别到二维码'),'缺少无二维码图片提示',10000);
        assert(input.value===text,'识别失败改写了已有内容');
      });
      await scenario('复制识别结果到真实系统剪贴板',async()=>{
        document.querySelector('.primary-button').click();
        await until(()=>document.querySelector('.status')?.textContent.includes('已复制文字'),'真实系统复制没有成功反馈');
        assert(calls.some(c=>c.method==='clipboard.writeText'&&c.params.text===text),'插件未调用真实 clipboard.writeText');
      });
    """#

    private static let timestampScript = #"""
      await until(()=>document.querySelector('input'),'真实时间戳插件未挂载');
      const input=document.querySelector('input'),values=()=>[...document.querySelectorAll('.row-value')].map(e=>e.textContent);
      await scenario('秒级时间戳和 UTC 已知向量',async()=>{
        type(input,'1727490309');await until(()=>values()[0]==='1727490309','秒级解析失败');
        assert(values()[1]==='1727490309000','秒转毫秒不一致');assert(values()[3]==='2024-09-28 02:25:09','UTC 秒级时间不一致');
      });
      await scenario('毫秒级时间戳保留 UTC 毫秒',async()=>{
        type(input,'1727490309123');await until(()=>values()[1]==='1727490309123','毫秒级解析失败');
        assert(values()[3]==='2024-09-28 02:25:09.123','UTC 毫秒丢失');
      });
      await scenario('带时区 ISO 日期转换和无效输入',async()=>{
        type(input,'2024-09-28T02:25:09Z');await until(()=>values()[0]==='1727490309','ISO 日期转换失败');
        type(input,'明天吃什么');await until(()=>document.querySelector('.status.invalid'),'无效输入没有提示');assert(values().length===0,'无效输入仍有结果');
      });
      await scenario('点击行和快捷键经真实桥复制',async()=>{
        type(input,'1727490309');await until(()=>values()[0]==='1727490309','恢复输入失败');document.querySelectorAll('.row')[1].click();
        await until(()=>calls.some(c=>c.method==='clipboard.writeText'&&c.params.text==='1727490309000'),'点击行没有复制毫秒');
        input.dispatchEvent(new KeyboardEvent('keydown',{key:'4',metaKey:true,bubbles:true,cancelable:true}));
        await until(()=>document.querySelector('.status')?.textContent.includes('已复制UTC 时间'),'快捷键没有完成真实系统复制');
        assert(calls.some(c=>c.method==='clipboard.writeText'&&c.params.text==='2024-09-28 02:25:09'),'快捷键复制参数错误');
      });
    """#
}
