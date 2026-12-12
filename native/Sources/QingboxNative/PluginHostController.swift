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
            let path = URLComponents(url: url, resolvingAgainstBaseURL: false)?.percentEncodedPath ?? ""
            let data: Data
            let mime: String
            if path == "/__qingbox_host__.html", let wrapper {
                data = Data(wrapper.utf8); mime = "text/html"
            } else {
                let file = try PluginManifest.resolveAsset(root: root, path: String(path.dropFirst()))
                mime = UTType(filenameExtension: file.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
                data = try Data(contentsOf: file)
            }
            let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "\(mime); charset=utf-8", "Access-Control-Allow-Origin": "*", "Cache-Control": "no-store", "Content-Security-Policy": Self.contentSecurityPolicy])!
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
    private var accentObserver: NSObjectProtocol?
    private var revealWorkItem: DispatchWorkItem?
    private var hasRevealed = false
    private var isClosed = false
    private let instanceHost = UUID().uuidString.lowercased()
    var hasWebView: Bool { webView != nil }
    var hasActiveToken: Bool { token != nil }
    var isWebViewRevealed: Bool { hasRevealed }
    var onBack: (() -> Void)?
    var onHide: (() -> Void)?
    var shortcutGet: ((String) -> String?)?
    var shortcutSet: ((String, String?) throws -> Void)?

    init(plugin: NativePlugin, command: PluginCommand, database: Database, clipboard: ClipboardService, hosts: HostsService) {
        self.plugin = plugin; self.command = command; self.database = database; self.clipboard = clipboard; self.hosts = hosts
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError("不支持从归档初始化插件") }

    override func loadView() {
        view = NSView()
        guard !isClosed, plugin.enabled, let manifest = plugin.manifest, command.pluginID == plugin.id, manifest.commands.contains(where: { $0.id == command.commandID }), let token else { return }
        Self.active?.close(); Self.active = self
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let relay = PluginMessageRelay(); relay.owner = self; self.relay = relay
        config.userContentController.add(relay, name: "qingbox")
        let entry = manifest.entry.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(CharacterSet(charactersIn: "?#%"))) ?? ""
        let url = "qingbox-plugin://\(instanceHost)/\(entry)"
        let values = Self.json(["token": token, "url": url, "command": command.commandID])
        let script = """
        (()=>{'use strict';const config=\(values);let port=null,open=true,latestThemeCSS=null;
        window.__qingboxReceive=(data)=>{if(open&&port)port.postMessage(data)};
        window.__qingboxSetThemeCSS=(css)=>{latestThemeCSS=css;const frame=document.querySelector('iframe');if(open&&frame&&frame.contentWindow)frame.contentWindow.postMessage({qingbox:'__theme_css__',css},'*')};
        window.__qingboxClose=()=>{open=false;if(port){port.onmessage=null;port.close();port=null}document.querySelector('iframe')?.remove();window.__qingboxReceive=null;window.__qingboxSetThemeCSS=null;window.__qingboxClose=null};
        addEventListener('DOMContentLoaded',()=>{const frame=document.createElement('iframe');frame.sandbox='allow-scripts';frame.allow='';frame.title='插件';frame.style='width:100%;height:100%;border:0';frame.onload=()=>{if(!open)return;if(port)port.close();const channel=new MessageChannel();port=channel.port1;port.onmessage=e=>{const d=e.data;if(!d||typeof d.id!=='number')return;if(typeof d.method!=='string'||(d.params!==undefined&&(!d.params||typeof d.params!=='object'||Array.isArray(d.params)))){port.postMessage({id:d.id,ok:false,error:{code:'invalid_params',message:'插件请求格式不正确'}});return}window.webkit.messageHandlers.qingbox.postMessage({token:config.token,id:d.id,method:d.method,params:d.params||{}})};if(latestThemeCSS!==null){frame.contentWindow.postMessage({qingbox:'__theme_css__',css:latestThemeCSS},'*')}frame.contentWindow.postMessage({qingbox:'init',protocol:1,theme:'light',locale:'zh-CN',command:config.command},'*',[channel.port2]);frame.focus()};frame.src=config.url;document.body.append(frame)})})();
        """
        config.userContentController.addUserScript(WKUserScript(source: script, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        // 主题只通过解析后的 DOM 头部插入，注释、属性或脚本文本中的 <head> 不参与定位；支持原地热更新 #qb-host-theme。
        let initialCSS = Self.json(Self.themeCSS(for: Theme.accentPalette))
        let themeScript = """
        (()=>{if(window===window.top)return;let latestCSS=\(initialCSS);let styleEl=null;
        function apply(css){latestCSS=css;if(styleEl&&styleEl.isConnected){styleEl.textContent=css;return}if(!document.head)return;styleEl=document.getElementById('qb-host-theme');if(!styleEl){styleEl=document.createElement('style');styleEl.id='qb-host-theme';document.head.prepend(styleEl)}styleEl.textContent=css}
        const observer=new MutationObserver(()=>{if(document.head){observer.disconnect();apply(latestCSS)}});
        observer.observe(document,{childList:true,subtree:true});
        addEventListener('message',e=>{if(e.source===parent&&e.data&&e.data.qingbox==='__theme_css__'&&typeof e.data.css==='string'){apply(e.data.css)}});
        apply(latestCSS)})();
        """
        config.userContentController.addUserScript(WKUserScript(source: themeScript, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        let wrapper = "<!doctype html><html><head><meta http-equiv='Content-Security-Policy' content=\"default-src 'none'; script-src 'unsafe-inline'; frame-src qingbox-plugin:; style-src 'unsafe-inline'; base-uri 'none'\"><style>html,body{height:100%;margin:0;background:transparent}</style></head><body></body></html>"
        let assets = PluginAssetHandler(root: plugin.directory, host: instanceHost, wrapper: wrapper); assetHandler = assets
        config.setURLSchemeHandler(assets, forURLScheme: PluginAssetHandler.scheme)
        let web = WKWebView(frame: .zero, configuration: config); webView = web
        web.navigationDelegate = self; web.uiDelegate = self
        web.setValue(false, forKey: "drawsBackground")
        // 初始透明防白闪，待 view.ready 或 180ms 兜底后平滑淡入。
        web.alphaValue = 0
        hasRevealed = false
        web.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(web)
        NSLayoutConstraint.activate([web.leadingAnchor.constraint(equalTo: view.leadingAnchor), web.trailingAnchor.constraint(equalTo: view.trailingAnchor), web.topAnchor.constraint(equalTo: view.topAnchor), web.bottomAnchor.constraint(equalTo: view.bottomAnchor)])

        let fallback = DispatchWorkItem { [weak self] in
            self?.revealWebView()
        }
        revealWorkItem = fallback
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(180), execute: fallback)

        themeObservation = NSApp.observe(\.effectiveAppearance, options: []) { [weak self] _, _ in
            Task { @MainActor [weak self] in
                self?.emit("theme.changed", payload: ["theme": "light"])
            }
        }
        accentObserver = NotificationCenter.default.addObserver(
            forName: Theme.accentDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.applyHostThemeCSS(Theme.accentPalette)
            }
        }
        web.load(URLRequest(url: URL(string: "qingbox-plugin://\(instanceHost)/__qingbox_host__.html")!))
    }

    func applyHostThemeCSS(_ palette: Theme.AccentPalette) {
        guard token != nil, !isClosed else { return }
        let css = Self.themeCSS(for: palette)
        webView?.evaluateJavaScript("window.__qingboxSetThemeCSS?.(\(Self.json(css)))", completionHandler: nil)
    }

    private func revealWebView() {
        guard !hasRevealed, !isClosed, let web = webView else { return }
        hasRevealed = true
        revealWorkItem?.cancel()
        revealWorkItem = nil
        if web.window != nil {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.14
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                web.animator().alphaValue = 1
            }
        } else {
            web.alphaValue = 1
        }
    }

    func close() {
        guard !isClosed else { return }; isClosed = true; token = nil
        revealWorkItem?.cancel(); revealWorkItem = nil
        themeObservation?.invalidate(); themeObservation = nil
        if let accentObserver {
            NotificationCenter.default.removeObserver(accentObserver)
            self.accentObserver = nil
        }
        if let web = webView {
            web.evaluateJavaScript("window.__qingboxClose?.()", completionHandler: nil)
            web.stopLoading(); web.navigationDelegate = nil; web.uiDelegate = nil
            web.configuration.userContentController.removeScriptMessageHandler(forName: "qingbox")
            web.configuration.userContentController.removeAllUserScripts()
            // WebKit 不支持撤销已注册的 scheme；清空处理器资源并销毁所属 WebView。
            web.removeFromSuperview()
        }
        relay?.owner = nil; relay = nil
        assetHandler?.invalidate(); assetHandler = nil; webView = nil
        if Self.active === self { Self.active = nil }
    }

    private func emit(_ event: String, payload: Any = NSNull()) { send(["event": event, "payload": payload]) }
    private func send(_ value: [String: Any]) { guard token != nil else { return }; webView?.evaluateJavaScript("window.__qingboxReceive?.(\(Self.json(value)))", completionHandler: nil) }
    private nonisolated static func json(_ value: Any) -> String { String(decoding: (try? JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed, .sortedKeys])) ?? Data("null".utf8), as: UTF8.self) }

    fileprivate func receive(_ message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame, message.webView === webView, message.frameInfo.request.url?.host == instanceHost, let body = message.body as? [String: Any], let currentToken = token, body["token"] as? String == currentToken, let id = body["id"] as? NSNumber, let method = body["method"] as? String, let params = body["params"] as? [String: Any] else { return }
        Task { @MainActor [weak self] in
            guard let self, self.token == currentToken else { return }
            do { let result = try await self.call(method: method, params: params); guard self.token == currentToken else { return }; self.send(["id": id, "ok": true, "result": result]) }
            catch { guard self.token == currentToken else { return }; let bridge = error as? PluginBridgeError; self.send(["id": id, "ok": false, "error": ["code": bridge?.code ?? "internal", "message": error.localizedDescription]]) }
        }
    }

    func call(method: String, params: [String: Any]) async throws -> Any {
        guard token != nil, !isClosed, plugin.enabled, let manifest = plugin.manifest else { throw PluginBridgeError(code: "permission_denied", message: "插件实例已失效") }
        let supported = ["clipboard.readText", "clipboard.writeText", "clipboard.list", "clipboard.copy", "hosts.get", "hosts.save", "view.ready", "view.back", "view.hide", "view.drag", "storage.get", "storage.set", "shortcuts.get", "shortcuts.set"]
        guard supported.contains(method) else { throw PluginBridgeError(code: "unsupported_method", message: "宿主不支持此方法") }
        guard manifest.allows(method: method) else { throw PluginBridgeError(code: "permission_denied", message: "插件没有所需权限") }
        func invalid(_ text: String) -> PluginBridgeError { PluginBridgeError(code: "invalid_params", message: text) }
        switch method {
        case "view.ready":
            revealWebView()
            emit("view.shown")
        case "view.back": let callback = onBack; close(); callback?()
        case "view.hide": let callback = onHide; close(); callback?()
        case "view.drag": if let event = NSApp.currentEvent { view.window?.performDrag(with: event) }
        case "storage.get", "storage.set":
            guard let key = params["key"] as? String, !key.isEmpty, key.utf8.count <= 128 else { throw invalid("存储键不正确") }
            if method == "storage.get" { return try database.pluginValue(pluginID: plugin.id, key: key) ?? NSNull() }
            guard let value = params["value"], let data = try? JSONSerialization.data(withJSONObject: value, options: .fragmentsAllowed), data.count <= 16 * 1024 * 1024 else { throw invalid("保存内容无效或超过 16 MB") }
            try database.setPluginValue(value, pluginID: plugin.id, key: key)
        case "shortcuts.get": return shortcutGet?(command.id) as Any? ?? NSNull()
        case "shortcuts.set":
            guard params["shortcut"] == nil || params["shortcut"] is NSNull || params["shortcut"] is String else { throw invalid("快捷键参数不正确") }
            guard let shortcutSet else { throw PluginBridgeError(code: "internal", message: "快捷键服务尚未连接") }
            try shortcutSet(command.id, params["shortcut"] as? String)
        case "clipboard.readText": guard let text = NSPasteboard.general.string(forType: .string) else { throw PluginBridgeError(code: "not_found", message: "剪贴板中没有文本内容") }; return text
        case "clipboard.writeText":
            guard let text = params["text"] as? String else { throw invalid("复制内容必须是文本") }
            NSPasteboard.general.clearContents(); guard NSPasteboard.general.setString(text, forType: .string) else { throw DataToolError("复制文本失败") }
        case "clipboard.list":
            guard let kind = params["kind"] as? String, ["all", "text", "image", "file"].contains(kind) else { throw invalid("剪贴板分类不正确") }
            return try clipboard.snapshot(kind: kind, since: (params["since"] as? NSNumber)?.uint64Value)
        case "clipboard.copy":
            guard let id = params["id"] as? NSNumber, id.doubleValue > 0, id.doubleValue == Double(id.int64Value) else { throw invalid("剪贴板记录标识不正确") }
            try clipboard.copy(id: id.int64Value)
        case "hosts.get": return try hosts.snapshot()
        case "hosts.save":
            guard let groups = params["groups"] as? [[String: Any]], let version = params["version"] as? String else { throw invalid("Hosts 分组参数不正确") }
            return try await hosts.save(groups: groups, version: version)
        default: break
        }
        return NSNull()
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url, url.scheme == PluginAssetHandler.scheme, url.host == instanceHost, action.targetFrame != nil else { decisionHandler(.cancel); return }
        let path = URLComponents(url: url, resolvingAgainstBaseURL: false)?.percentEncodedPath ?? ""
        if action.targetFrame?.isMainFrame == true { decisionHandler(path == "/__qingbox_host__.html" ? .allow : .cancel); return }
        decisionHandler((try? PluginManifest.resolveAsset(root: plugin.directory, path: String(path.dropFirst()))) != nil ? .allow : .cancel)
    }
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? { nil }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { close() }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { close() }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { close() }

    static var themeCSS: String { themeCSS(for: Theme.accentPalette) }

    static func themeCSS(for palette: Theme.AccentPalette) -> String {
        """
        /*
         * 轻匣插件主题：由宿主在插件页面 <head> 最前面自动注入，并随 macOS 系统强调色实时热更新。
         * 插件只引用这里的变量，不写死颜色；基础样式全部包在 :where() 中（优先级 0），插件自定义样式总能覆盖。
         */
        :root {
          color-scheme: light;

          /* 字体 */
          --qb-font: "SF Pro Text", "PingFang SC", -apple-system, BlinkMacSystemFont, sans-serif;
          --qb-font-mono: "SFMono-Regular", "SF Mono", Menlo, Consolas, monospace;

          /* 文字：正文、次要说明、占位与禁用 */
          --qb-text: #1d232b;
          --qb-text-secondary: rgba(28, 36, 48, .58);
          --qb-text-tertiary: rgba(28, 36, 48, .40);

          /* 浅色毛玻璃 L1/L2 分区与控件面 */
          --qb-surface: rgba(28, 36, 48, .035);
          --qb-surface-raised: rgba(255, 255, 255, .62);
          --qb-surface-raised-hover: rgba(255, 255, 255, .82);
          --qb-surface-raised-focus: rgba(255, 255, 255, .92);
          --qb-hover: rgba(28, 36, 48, .06);
          --qb-pressed: rgba(28, 36, 48, .10);
          --qb-selected: \(palette.selectedCSS);
          --qb-border: rgba(28, 36, 48, .09);
          --qb-border-control: rgba(28, 36, 48, .11);
          --qb-border-strong: rgba(28, 36, 48, .17);
          --qb-track: rgba(28, 36, 48, .18);

          /* macOS 系统强调色实时派生 */
          --qb-accent: \(palette.accentHex);
          --qb-accent-hover: \(palette.accentHoverHex);
          --qb-accent-text: \(palette.accentTextHex);
          --qb-accent-soft: \(palette.accentSoftCSS);
          --qb-accent-soft-hover: \(palette.accentSoftHoverCSS);
          --qb-accent-border: \(palette.accentBorderCSS);
          --qb-on-accent: \(palette.onAccentHex);

          /* 状态色 */
          --qb-danger: #b83a3a;
          --qb-danger-soft: rgba(184, 58, 58, .10);
          --qb-danger-soft-hover: rgba(184, 58, 58, .17);
          --qb-danger-border: rgba(184, 58, 58, .26);
          --qb-warning: #8a6a2e;
          --qb-warning-soft: rgba(196, 150, 60, .13);

          /* 选中文字、焦点描边 */
          --qb-selection: \(palette.selectionCSS);
          --qb-focus: \(palette.focusCSS);

          /* 弹出层（确认框、设置浮层） */
          --qb-popover: #fbfcfe;
          --qb-popover-border: rgba(28, 36, 48, .12);
          --qb-shadow: 0 12px 36px rgba(24, 32, 44, .14);
          --qb-shadow-small: 0 1px 2px rgba(24, 32, 44, .06);
          --qb-scrim: rgba(240, 243, 247, .28);

          /* 统一圆角 */
          --qb-radius: 8px;
          --qb-radius-small: 6px;
          --qb-radius-card: 10px;
          --qb-radius-button: 7px;
          --qb-radius-keycap: 5px;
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

        :where(*::-webkit-scrollbar) { width: 6px; height: 6px; }
        :where(*::-webkit-scrollbar-track) { background: transparent; }
        :where(*::-webkit-scrollbar-thumb) { background: rgba(28, 36, 48, .16); border-radius: 999px; }
        :where(*::-webkit-scrollbar-thumb:hover) { background: rgba(28, 36, 48, .28); }
        :where(*::-webkit-scrollbar-corner) { background: transparent; }

        :where(select) {
          appearance: none;
          -webkit-appearance: none;
          background-color: var(--qb-surface-raised);
          background-image: url("data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' width='12' height='12' viewBox='0 0 12 12' fill='none'%3E%3Cpath d='M3 4.5L6 7.5L9 4.5' stroke='%2357606b' stroke-width='1.4' stroke-linecap='round' stroke-linejoin='round'/%3E%3C/svg%3E");
          background-repeat: no-repeat;
          background-position: right 8px center;
          border: 1px solid var(--qb-border-control);
          border-radius: var(--qb-radius-button);
          padding: 4px 26px 4px 10px;
          box-shadow: var(--qb-shadow-small);
          transition: background-color .12s ease, border-color .12s ease;
        }
        :where(select:hover) { background-color: var(--qb-surface-raised-hover); }
        :where(select:focus) { background-color: var(--qb-surface-raised-focus); }
        """
    }
}
