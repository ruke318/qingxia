import AppKit
import QingboxCore

@MainActor final class ApplicationDelegate:NSObject,NSApplicationDelegate {
    private var database:Database!
    private var launcher:LauncherController!
    private var clipboard:ClipboardService!
    private var hosts:HostsService!
    private var shortcuts:ShortcutManager!
    private var catalog:PluginCatalog!
    private var capture:CaptureCoordinator!
    private var activePlugin:PluginHostController?
    private var statusItem:NSStatusItem?
        func applicationDidFinishLaunching(_ notification:Notification){
        do{
            if Bundle.main.object(forInfoDictionaryKey:"QingboxPreviewData") as? Bool == true {
                let root=FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/local.qingbox.desktop.swift-preview")
                setenv("QINGBOX_DATA_DIR",root.path,1)
            }
            database=try Database();clipboard=ClipboardService(database:database);hosts=HostsService(database:database)
            catalog=PluginCatalog(database:database);try catalog.reload()
            shortcuts=ShortcutManager(database:database);capture=CaptureCoordinator(database:database);launcher=LauncherController()
            try initializeDefaults()
            launcher.onCommand={ [weak self] id in self?.perform(id,fromSearch:true) }
            launcher.onSettings={ [weak self] in self?.showSettings() }
            launcher.onDiagnostic={ [weak self] message in self?.log(message) }
            launcher.onDismiss={ [weak self] in self?.releasePlugin();self?.shortcuts.recording=false;self?.shortcuts.onRecorded=nil }
            launcher.isRecordingShortcut={ [weak self] in self?.shortcuts.recording==true }
            launcher.isFocusRecoveryBlocked={ [weak self] in self?.capture.isActive==true }
            capture.onNotice={ [weak self] message in self?.launcher.showNotice(message) }
            capture.onDiagnostic={ [weak self] message in self?.log(message) }
            shortcuts.onTrigger={ [weak self] id in self?.perform(id,fromSearch:false) }
            shortcuts.onChange={ [weak self] id,value in if id=="fullscreen"{self?.launcher.fullscreenShortcut=value} }
            reloadCommands()
            setupMenus();launcher.showLauncher()
            log("原生主程序启动，网页插件实例数 0")
        }catch{let alert=NSAlert(error:error);alert.runModal();NSApp.terminate(nil)}
    }
    private func initializeDefaults() throws {
        for (marker,key,value) in [("screenshot:initialized","screenshot_shortcut","Alt+Shift+A"),("recording:initialized","recording_shortcut","Alt+Shift+R")] {
            if try database.value(marker)==nil{if try database.value(key)==nil{try database.set(value,for:key)};try database.set("true",for:marker)}
        }
    }
    private func reloadCommands(){
        if catalog.plugins.first(where:{$0.id=="clipboard-history"})?.enabled == true {clipboard.start()} else {clipboard.stop()}
        launcher.commands=[SearchEntry(id:"screenshot",title:"截图",subtitle:"框选、标注、复制与贴图",kind:.command,keywords:["截图","screenshot","capture"]),SearchEntry(id:"recording",title:"录屏",subtitle:"区域录制，可选系统声音与麦克风",kind:.command,keywords:["录屏","record","video"])] + catalog.commands.map{command in SearchEntry(id:command.id,title:command.title,subtitle:catalog.plugins.first{$0.id==command.pluginID}?.name ?? "插件",kind:.command,keywords:command.keywords)}
        launcher.commandIcons=Dictionary(uniqueKeysWithValues:launcher.commands.map{($0.id,catalog.icon(for:$0.id))})
        if Bundle.main.object(forInfoDictionaryKey:"QingboxDisableHotkeys") as? Bool != true{shortcuts.reload(commandIDs:catalog.commands.map(\.id))}
        launcher.fullscreenShortcut=shortcuts.values["fullscreen"] ?? "Super+Control+F"
    }
    private func perform(_ id:String,fromSearch:Bool){
        switch id{
        case "launcher":if !capture.isRecording{capture.cancel()};launcher.reopen()
        case "screenshot":if fromSearch{launcher.hide()};capture.startScreenshot()
        case "recording":if capture.isRecording{capture.stopRecording()}else{launcher.hide();capture.startRecording()}
        case "fullscreen":launcher.toggleFullscreen()
        default:
            guard let command=catalog.commands.first(where:{$0.id==id}),let plugin=catalog.plugins.first(where:{$0.id==command.pluginID}),plugin.enabled else{launcher.showNotice("插件已停用或不存在，请在设置中检查");return}
            if plugin.manifest == nil{
                let controller:NSViewController
                switch plugin.id{
                case "clipboard-history":controller=ClipboardViewController(service:clipboard)
                case "hosts-switch":controller=HostsViewController(service:hosts)
                case "json-tools":controller=FormatterViewController(database:database)
                default:return
                }
                launcher.show(controller, pluginCommandID: id)
            }else{
                let controller=PluginHostController(plugin:plugin,command:command,database:database,clipboard:clipboard,hosts:hosts)
                controller.onBack={ [weak self] in self?.launcher.showLauncher() }
                controller.onHide={ [weak self] in self?.launcher.hide() }
                controller.shortcutGet={ [weak self] id in self?.shortcuts.values[id] }
                controller.shortcutSet={ [weak self] id,value in guard let self else{return};try self.shortcuts.save(id,value:value) }
                launcher.show(controller, pluginCommandID: id);activePlugin=controller
                log("打开网页插件：\(plugin.id)，活动实例数 1")
            }
        }
    }
    private func releasePlugin(){if activePlugin != nil{activePlugin?.close();activePlugin=nil;log("关闭网页插件，活动实例数 0")}}
    private func showSettings(tab:Int=0){
        if !launcher.isVisible{launcher.showLauncher()}
        let builtin=[ShortcutSettingsRow(id:"launcher",title:"唤起轻匣",group:"轻匣"),ShortcutSettingsRow(id:"fullscreen",title:"插件全屏",group:"轻匣"),ShortcutSettingsRow(id:"screenshot",title:"截图",group:"轻匣",suggestion:"Alt+Shift+A"),ShortcutSettingsRow(id:"recording",title:"录屏",group:"轻匣",suggestion:"Alt+Shift+R")]
        let pluginRows=catalog.plugins.flatMap{plugin in plugin.commands.map{ShortcutSettingsRow(id:$0.id,title:$0.title,group:plugin.name,suggestion:$0.suggestedShortcut,enabled:plugin.enabled && plugin.error==nil)}}
        let controller=SettingsController(manager:shortcuts,shortcuts:builtin+pluginRows,plugins:catalog.plugins.map{PluginSettingsRow(id:$0.id,name:$0.name,version:$0.version,builtin:$0.builtin,enabled:$0.enabled,error:$0.error)},pluginIcons:Dictionary(uniqueKeysWithValues:catalog.plugins.map{($0.id,catalog.icon(for:$0.id))}),selectedTab:tab)
        controller.onBack={ [weak self] in self?.launcher.showLauncher() }
        controller.onImport={ [weak self] url in try self?.catalog.importPlugin(from:url) }
        controller.onEnable={ [weak self] id,enabled in guard let self,let plugin=self.catalog.plugins.first(where:{$0.id==id})else{return};try self.catalog.setEnabled(plugin,enabled:enabled) }
        controller.onRemove={ [weak self] id in guard let self,let plugin=self.catalog.plugins.first(where:{$0.id==id})else{return};try self.catalog.removePlugin(plugin) }
        controller.onReload={ [weak self,weak controller] in let tab=controller?.selectedTab ?? 0;self?.reloadCommands();self?.showSettings(tab:tab) }
        launcher.show(controller)
    }
    private func setupMenus(){
        let main=NSMenu(),application=NSMenu(),appItem=NSMenuItem();appItem.submenu=application;main.addItem(appItem)
        let show=NSMenuItem(title:"打开轻匣",action:#selector(openLauncher),keyEquivalent:"");show.target=self;application.addItem(show)
        let settings=NSMenuItem(title:"设置…",action:#selector(settingsAction),keyEquivalent:",");settings.target=self;application.addItem(settings)
        application.addItem(.separator());application.addItem(NSMenuItem(title:"退出轻匣",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q"))
        let edit=NSMenu(title:"编辑"),editItem=NSMenuItem(title:"编辑",action:nil,keyEquivalent:"");editItem.submenu=edit;main.addItem(editItem)
        for (title,action,key) in [("撤销",Selector(("undo:")),"z"),("重做",Selector(("redo:")),"Z"),("剪切",#selector(NSText.cut(_:)),"x"),("复制",#selector(NSText.copy(_:)),"c"),("粘贴",#selector(NSText.paste(_:)),"v"),("全选",#selector(NSText.selectAll(_:)),"a")] {edit.addItem(NSMenuItem(title:title,action:action,keyEquivalent:key))}
        let find=NSMenuItem(title:"查找…",action:#selector(NSTextView.performFindPanelAction(_:)),keyEquivalent:"f");find.tag=1;edit.addItem(find)
        NSApp.mainMenu=main
        let status=NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength);status.button?.title="匣"
        let tray=NSMenu()
        for (title,action) in [("打开轻匣",#selector(openLauncher)),("截图",#selector(screenshotAction)),("录屏 / 停止录屏",#selector(recordAction)),("设置与插件",#selector(settingsAction))]{let item=NSMenuItem(title:title,action:action,keyEquivalent:"");item.target=self;tray.addItem(item)}
        tray.addItem(.separator());tray.addItem(NSMenuItem(title:"退出轻匣",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q"));status.menu=tray;statusItem=status
    }
    @objc private func openLauncher(){perform("launcher",fromSearch:false)}
    @objc private func screenshotAction(){perform("screenshot",fromSearch:true)}
    @objc private func recordAction(){perform("recording",fromSearch:true)}
    @objc private func settingsAction(){showSettings()}
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows:Bool)->Bool{launcher?.reopen();return true}
    func applicationShouldTerminate(_ sender:NSApplication)->NSApplication.TerminateReply{
        if capture?.isRecording==true{
            capture.finishBeforeTermination { sender.reply(toApplicationShouldTerminate:true) }
            return .terminateLater
        }
        return .terminateNow
    }
    func applicationWillTerminate(_ notification:Notification){launcher?.hide();capture?.cancel();releasePlugin();clipboard?.stop();shortcuts?.stop()}
    private func log(_ message:String){
        let directory=FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/轻匣")
        try? FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
        let file=directory.appendingPathComponent("native.log")
        if !FileManager.default.fileExists(atPath:file.path){FileManager.default.createFile(atPath:file.path,contents:nil)}
        guard let handle=try? FileHandle(forWritingTo:file)else{return};defer{try?handle.close()};_ = try?handle.seekToEnd();try?handle.write(contentsOf:Data("\(Date()) \(message)\n".utf8))
    }
}
