import AppKit
import WebKit
import UniformTypeIdentifiers
import QingboxCore

private struct PluginBridgeError: LocalizedError {
    let code: String
    let message: String
    var errorDescription: String? { message }
}

// WebKit 持有转发器，转发器仅弱引用控制器，避免脚本处理器形成循环。
@MainActor private final class PluginMessageRelay: NSObject, WKScriptMessageHandler {
    weak var owner: PluginHostController?
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) { owner?.receive(message) }
}

private final class PluginAssetHandler: NSObject, WKURLSchemeHandler {
    var root: URL?
    let host: String
    var wrapper: String?
    static let scheme = "qingbox-plugin"
    static let contentSecurityPolicy = "default-src 'none'; script-src 'unsafe-inline' 'unsafe-eval' qingbox-plugin: blob:; style-src 'unsafe-inline' qingbox-plugin:; img-src qingbox-plugin: data: blob:; font-src qingbox-plugin: data:; connect-src qingbox-plugin:; worker-src qingbox-plugin: blob:; frame-src qingbox-plugin:; base-uri 'none'; form-action 'none'"
    init(root: URL, host: String, wrapper: String) { self.root = root; self.host = host; self.wrapper = wrapper }
    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        do {
            guard let url = task.request.url, url.scheme == Self.scheme, url.host == host, url.query == nil, let root else { throw DataToolError("插件资源请求已失效") }
            let path = URLComponents(url:url,resolvingAgainstBaseURL:false)?.percentEncodedPath ?? ""
            let data: Data
            let mime: String
            if path == "/__qingbox_host__.html", let wrapper {
                data = Data(wrapper.utf8); mime = "text/html"
            } else {
                let file = try PluginManifest.resolveAsset(root:root,path:String(path.dropFirst()))
                mime = UTType(filenameExtension:file.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
                data = try Data(contentsOf:file)
            }
            let response = HTTPURLResponse(url:url,statusCode:200,httpVersion:"HTTP/1.1",headerFields:["Content-Type":"\(mime); charset=utf-8","Access-Control-Allow-Origin":"*","Cache-Control":"no-store","Content-Security-Policy":Self.contentSecurityPolicy] )!
            task.didReceive(response); task.didReceive(data); task.didFinish()
        } catch { task.didFailWithError(error) }
    }
    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {}
    func invalidate() { root = nil; wrapper = nil }
}

@MainActor final class PluginHostController: NSViewController, WKNavigationDelegate, WKUIDelegate {
    private static weak var active: PluginHostController?
    private let plugin: NativePlugin
    private let command: PluginCommand
    private let database: Database
    private let clipboard: ClipboardService
    private let hosts: HostsService
    private var webView: WKWebView?
    private var assetHandler: PluginAssetHandler?
    private var relay: PluginMessageRelay?
    private var token: String? = UUID().uuidString
    private var themeObservation: NSKeyValueObservation?
    private var isClosed = false
    private let instanceHost = UUID().uuidString.lowercased()
    var hasWebView: Bool { webView != nil }
    var hasActiveToken: Bool { token != nil }
    var onBack: (() -> Void)?
    var onHide: (() -> Void)?
    var shortcutGet: ((String) -> String?)?
    var shortcutSet: ((String,String?) throws -> Void)?

    init(plugin: NativePlugin, command: PluginCommand, database: Database, clipboard: ClipboardService, hosts: HostsService) {
        self.plugin = plugin; self.command = command; self.database = database; self.clipboard = clipboard; self.hosts = hosts
        super.init(nibName:nil,bundle:nil)
    }
    required init?(coder: NSCoder) { fatalError("不支持从归档初始化插件") }
    override func loadView() {
        view = NSView()
        guard !isClosed, plugin.enabled, let manifest = plugin.manifest, command.pluginID == plugin.id, manifest.commands.contains(where:{$0.id == command.commandID}), let token else { return }
        Self.active?.close(); Self.active = self
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let relay = PluginMessageRelay(); relay.owner = self; self.relay = relay
        config.userContentController.add(relay,name:"qingbox")
        let entry = manifest.entry.addingPercentEncoding(withAllowedCharacters:.urlPathAllowed.subtracting(CharacterSet(charactersIn:"?#%"))) ?? ""
        let url = "qingbox-plugin://\(instanceHost)/\(entry)"
        let values = Self.json(["token":token,"url":url,"command":command.commandID])
        let script = """
        (()=>{'use strict';const config=\(values);let port=null,open=true;
        window.__qingboxReceive=(data)=>{if(open&&port)port.postMessage(data)};
        window.__qingboxClose=()=>{open=false;if(port){port.onmessage=null;port.close();port=null}document.querySelector('iframe')?.remove();window.__qingboxReceive=null;window.__qingboxClose=null};
        addEventListener('DOMContentLoaded',()=>{const frame=document.createElement('iframe');frame.sandbox='allow-scripts';frame.allow='';frame.title='插件';frame.style='width:100%;height:100%;border:0';frame.onload=()=>{if(!open)return;if(port)port.close();const channel=new MessageChannel();port=channel.port1;port.onmessage=e=>{const d=e.data;if(!d||typeof d.id!=='number')return;if(typeof d.method!=='string'||(d.params!==undefined&&(!d.params||typeof d.params!=='object'||Array.isArray(d.params)))){port.postMessage({id:d.id,ok:false,error:{code:'invalid_params',message:'插件请求格式不正确'}});return}window.webkit.messageHandlers.qingbox.postMessage({token:config.token,id:d.id,method:d.method,params:d.params||{}})};frame.contentWindow.postMessage({qingbox:'init',protocol:1,theme:matchMedia('(prefers-color-scheme: dark)').matches?'dark':'light',locale:'zh-CN',command:config.command},'*',[channel.port2]);frame.focus()};frame.src=config.url;document.body.append(frame)})})();
        """
        config.userContentController.addUserScript(WKUserScript(source:script,injectionTime:.atDocumentStart,forMainFrameOnly:true))
        // 主题只通过解析后的 DOM 头部插入，注释、属性或脚本文本中的 <head> 不参与定位。
        let css = Self.json(Self.themeCSS)
        let themeScript = """
        (()=>{if(window===window.top)return;let installed=false;const observer=new MutationObserver(install);function install(){if(installed||!document.head)return;installed=true;observer.disconnect();const style=document.createElement('style');style.textContent=\(css);document.head.prepend(style)}observer.observe(document,{childList:true,subtree:true});install()})();
        """
        config.userContentController.addUserScript(WKUserScript(source:themeScript,injectionTime:.atDocumentStart,forMainFrameOnly:false))
        let wrapper = "<!doctype html><html><head><meta http-equiv='Content-Security-Policy' content=\"default-src 'none'; script-src 'unsafe-inline'; frame-src qingbox-plugin:; style-src 'unsafe-inline'; base-uri 'none'\"><style>html,body{height:100%;margin:0;background:transparent}</style></head><body></body></html>"
        let assets = PluginAssetHandler(root:plugin.directory,host:instanceHost,wrapper:wrapper); assetHandler = assets
        config.setURLSchemeHandler(assets,forURLScheme:PluginAssetHandler.scheme)
        let web = WKWebView(frame:.zero,configuration:config); webView = web
        web.navigationDelegate = self; web.uiDelegate = self
        web.setValue(false,forKey:"drawsBackground")
        web.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(web)
        NSLayoutConstraint.activate([web.leadingAnchor.constraint(equalTo:view.leadingAnchor),web.trailingAnchor.constraint(equalTo:view.trailingAnchor),web.topAnchor.constraint(equalTo:view.topAnchor),web.bottomAnchor.constraint(equalTo:view.bottomAnchor)])
        themeObservation = NSApp.observe(\.effectiveAppearance,options:[]) { [weak self] _,_ in Task { @MainActor [weak self] in self?.emit("theme.changed",payload:["theme":NSApp.effectiveAppearance.bestMatch(from:[.darkAqua,.aqua]) == .darkAqua ? "dark":"light"]) } }
        web.load(URLRequest(url:URL(string:"qingbox-plugin://\(instanceHost)/__qingbox_host__.html")!))
    }
    func close() {
        guard !isClosed else { return }; isClosed = true; token = nil
        themeObservation?.invalidate(); themeObservation = nil
        if let web = webView {
            web.evaluateJavaScript("window.__qingboxClose?.()",completionHandler:nil)
            web.stopLoading(); web.navigationDelegate = nil; web.uiDelegate = nil
            web.configuration.userContentController.removeScriptMessageHandler(forName:"qingbox")
            web.configuration.userContentController.removeAllUserScripts()
            // WebKit 不支持撤销已注册的 scheme；清空处理器资源并销毁所属 WebView。
            web.removeFromSuperview()
        }
        relay?.owner = nil; relay = nil
        assetHandler?.invalidate(); assetHandler = nil; webView = nil
        if Self.active === self { Self.active = nil }
    }
    private func emit(_ event: String,payload: Any = NSNull()) { send(["event":event,"payload":payload]) }
    private func send(_ value: [String:Any]) { guard token != nil else { return }; webView?.evaluateJavaScript("window.__qingboxReceive?.(\(Self.json(value)))",completionHandler:nil) }
    private nonisolated static func json(_ value: Any) -> String { String(decoding:(try? JSONSerialization.data(withJSONObject:value,options:[.fragmentsAllowed,.sortedKeys])) ?? Data("null".utf8),as:UTF8.self) }
    fileprivate func receive(_ message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame, message.webView === webView, message.frameInfo.request.url?.host == instanceHost, let body = message.body as? [String:Any], let currentToken = token, body["token"] as? String == currentToken, let id = body["id"] as? NSNumber, let method = body["method"] as? String, let params = body["params"] as? [String:Any] else { return }
        Task { @MainActor [weak self] in
            guard let self, self.token == currentToken else { return }
            do { let result = try await self.call(method:method,params:params); guard self.token == currentToken else { return }; self.send(["id":id,"ok":true,"result":result]) }
            catch { guard self.token == currentToken else { return }; let bridge = error as? PluginBridgeError; self.send(["id":id,"ok":false,"error":["code":bridge?.code ?? "internal","message":error.localizedDescription]]) }
        }
    }
    func call(method: String, params: [String:Any]) async throws -> Any {
        guard token != nil, !isClosed, plugin.enabled, let manifest = plugin.manifest else { throw PluginBridgeError(code:"permission_denied",message:"插件实例已失效") }
        let supported = ["clipboard.readText","clipboard.writeText","clipboard.list","clipboard.copy","hosts.get","hosts.save","view.ready","view.back","view.hide","view.drag","storage.get","storage.set","shortcuts.get","shortcuts.set"]
        guard supported.contains(method) else { throw PluginBridgeError(code:"unsupported_method",message:"宿主不支持此方法") }
        guard manifest.allows(method:method) else { throw PluginBridgeError(code:"permission_denied",message:"插件没有所需权限") }
        func invalid(_ text: String) -> PluginBridgeError { PluginBridgeError(code:"invalid_params",message:text) }
        switch method {
        case "view.ready": emit("view.shown")
        case "view.back": let callback = onBack; close(); callback?()
        case "view.hide": let callback = onHide; close(); callback?()
        case "view.drag": if let event = NSApp.currentEvent { view.window?.performDrag(with:event) }
        case "storage.get","storage.set":
            guard let key = params["key"] as? String, !key.isEmpty, key.utf8.count <= 128 else { throw invalid("存储键不正确") }
            if method == "storage.get" { return try database.pluginValue(pluginID:plugin.id,key:key) ?? NSNull() }
            guard let value = params["value"], let data = try? JSONSerialization.data(withJSONObject:value,options:.fragmentsAllowed), data.count <= 16*1024*1024 else { throw invalid("保存内容无效或超过 16 MB") }
            try database.setPluginValue(value,pluginID:plugin.id,key:key)
        case "shortcuts.get": return shortcutGet?(command.id) as Any? ?? NSNull()
        case "shortcuts.set":
            guard params["shortcut"] == nil || params["shortcut"] is NSNull || params["shortcut"] is String else { throw invalid("快捷键参数不正确") }
            guard let shortcutSet else { throw PluginBridgeError(code:"internal",message:"快捷键服务尚未连接") }
            try shortcutSet(command.id,params["shortcut"] as? String)
        case "clipboard.readText": guard let text = NSPasteboard.general.string(forType:.string) else { throw PluginBridgeError(code:"not_found",message:"剪贴板中没有文本内容") }; return text
        case "clipboard.writeText":
            guard let text = params["text"] as? String else { throw invalid("复制内容必须是文本") }
            NSPasteboard.general.clearContents(); guard NSPasteboard.general.setString(text,forType:.string) else { throw DataToolError("复制文本失败") }
        case "clipboard.list":
            guard let kind = params["kind"] as? String, ["all","text","image","file"].contains(kind) else { throw invalid("剪贴板分类不正确") }
            return try clipboard.snapshot(kind:kind,since:(params["since"] as? NSNumber)?.uint64Value)
        case "clipboard.copy":
            guard let id = params["id"] as? NSNumber, id.doubleValue > 0, id.doubleValue == Double(id.int64Value) else { throw invalid("剪贴板记录标识不正确") }
            try clipboard.copy(id:id.int64Value)
        case "hosts.get": return try hosts.snapshot()
        case "hosts.save":
            guard let groups = params["groups"] as? [[String:Any]], let version = params["version"] as? String else { throw invalid("Hosts 分组参数不正确") }
            return try await hosts.save(groups:groups,version:version)
        default: break
        }
        return NSNull()
    }
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url, url.scheme == PluginAssetHandler.scheme, url.host == instanceHost, action.targetFrame != nil else { decisionHandler(.cancel); return }
        let path = URLComponents(url:url,resolvingAgainstBaseURL:false)?.percentEncodedPath ?? ""
        if action.targetFrame?.isMainFrame == true { decisionHandler(path == "/__qingbox_host__.html" ? .allow:.cancel); return }
        decisionHandler((try? PluginManifest.resolveAsset(root:plugin.directory,path:String(path.dropFirst()))) != nil ? .allow:.cancel)
    }
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? { nil }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { close() }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { close() }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { close() }
    nonisolated static let themeCSS = #"""
/*
 * 轻匣插件主题：由宿主在插件页面 <head> 最前面自动注入，随应用一起更新。
 * 插件只引用这里的变量，不写死颜色；调整面板材质、主色或将来支持深色模式时，只改本文件，插件无需改动。
 * 面板背后是半透明玻璃：分区、按钮、选中态一律使用半透明色；只有浮在内容上的弹出层使用实色。
 * 基础样式都包在 :where() 中，优先级为 0，插件自己的样式总能覆盖。
 */
:root {
  color-scheme: light;

  /* 字体 */
  --qb-font: "SF Pro Text", "PingFang SC", -apple-system, BlinkMacSystemFont, sans-serif;
  --qb-font-mono: "SFMono-Regular", "SF Mono", Menlo, Consolas, monospace;

  /* 文字：正文、次要说明、占位与禁用 */
  --qb-text: #262b31;
  --qb-text-secondary: #5f6870;
  --qb-text-tertiary: #8d969f;

  /* 分区与控件：均为半透明，透出面板材质 */
  --qb-surface: rgba(42, 49, 59, .035);      /* 侧栏、工具栏、底栏等分区 */
  --qb-surface-raised: rgba(255, 255, 255, .38); /* 输入框、卡片、次要按钮 */
  --qb-surface-raised-hover: rgba(255, 255, 255, .6);
  --qb-hover: rgba(42, 49, 59, .06);
  --qb-pressed: rgba(42, 49, 59, .1);
  --qb-selected: rgba(63, 127, 99, .16);     /* 列表选中行、分段控件选中项 */
  --qb-border: rgba(42, 49, 59, .09);
  --qb-border-strong: rgba(42, 49, 59, .17);
  --qb-track: rgba(42, 49, 59, .18);          /* 开关、进度条的底轨 */

  /* 主色：实色用于文字、图标、开关；浅色用于主要按钮与标签底色 */
  --qb-accent: #3f7f63;
  --qb-accent-text: #2f6a50;
  --qb-accent-soft: rgba(63, 127, 99, .14);
  --qb-accent-soft-hover: rgba(63, 127, 99, .22);
  --qb-accent-border: rgba(63, 127, 99, .28);
  --qb-on-accent: #fff;

  /* 状态色 */
  --qb-danger: #b83a3a;
  --qb-danger-soft: rgba(184, 58, 58, .1);
  --qb-danger-soft-hover: rgba(184, 58, 58, .17);
  --qb-danger-border: rgba(184, 58, 58, .26);
  --qb-warning: #8a6a2e;
  --qb-warning-soft: rgba(196, 150, 60, .13);

  /* 选中文字、焦点描边 */
  --qb-selection: rgba(63, 127, 99, .22);
  --qb-focus: rgba(63, 127, 99, .55);

  /* 弹出层（确认框、设置浮层）：浮在内容之上，使用实色保证可读 */
  --qb-popover: #fbfcfb;
  --qb-popover-border: rgba(42, 49, 59, .12);
  --qb-shadow: 0 12px 40px rgba(32, 47, 65, .14);
  --qb-shadow-small: 0 1px 2px rgba(32, 47, 65, .14); /* 开关圆点、浮起的小控件 */
  --qb-scrim: rgba(240, 244, 242, .25);

  /* 圆角 */
  --qb-radius: 8px;
  --qb-radius-small: 6px;
}

:where(html, body) {
  margin: 0;
  background: transparent;
  color: var(--qb-text);
  font-family: var(--qb-font);
  font-synthesis: none;
  -webkit-font-smoothing: antialiased;
}

:where(button, input, textarea, select) { font: inherit; color: inherit; }
:where(:focus-visible) { outline: 2px solid var(--qb-focus); outline-offset: 2px; }
::selection { background: var(--qb-selection); }

"""#
}
