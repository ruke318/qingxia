import AppKit
import ScreenCaptureKit
import QingboxCore

@MainActor final class CaptureCoordinator {
    private let database:Database
    private var state=CaptureSessionState()
    private var task:Task<Void,Never>?
    private var panels:[CapturePanel]=[]
    private var recorder:RecordingController?
    private var longShot:LongCaptureController?
    private var longPreview:LongCaptureController?
    private var pins:[PinController]=[]
    private var selectingRecording=false
    var onNotice:((String)->Void)?
    var onDiagnostic:((String)->Void)?
    var onRecordingStateChange:((Bool)->Void)?
    var isRecording:Bool {recorder != nil}
    var isActive:Bool {state.active}
    init(database:Database){self.database=database}
    func startScreenshot(){begin(recording:false)}
    func startRecording(){if isRecording {stopRecording()}else{begin(recording:true)}}
    func stopRecording(){recorder?.stop()}
    func cancel(){if recorder != nil {stopRecording();return};state.cancel();task?.cancel();task=nil;longShot?.cancel();longShot=nil;releasePanels()}
    func finishBeforeTermination(_ done:@escaping()->Void){if let recorder {recorder.onStoppedForTermination=done;recorder.stop()}else{cancel();done()}}
    private func preference(_ key:String,_ fallback:Bool=false)->Bool {
        guard let raw=try? database.value(key) else{return fallback}
        if let data=raw.data(using:.utf8),let values=(try? JSONSerialization.jsonObject(with:data)) as? [String:Any] {return values["enabled"] as? Bool ?? fallback}
        return raw == "true" || raw == "1"
    }
    private func begin(recording:Bool) {
        guard recorder==nil,longShot==nil,let generation=state.begin() else{return}
        let startedAt=ProcessInfo.processInfo.systemUptime
        selectingRecording=recording
        task=Task { [weak self] in
            do {
                let content=try await SCShareableContent.excludingDesktopWindows(false,onScreenWindowsOnly:true)
                var frames:[(NSScreen,CGImage,SCDisplay)]=[]
                for screen in NSScreen.screens {
                    guard let number=screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,let display=content.displays.first(where:{$0.displayID==number.uint32Value}) else{continue}
                    let filter=SCContentFilter(display:display,excludingWindows:[])
                    let config=CaptureResolution.configuration(pointSize:filter.contentRect.size,pixelScale:CGFloat(filter.pointPixelScale));config.showsCursor=false
                    let image=try await SCScreenshotManager.captureImage(contentFilter:filter,configuration:config)
                    self?.onDiagnostic?("截图显示器 \(display.displayID)：逻辑 \(filter.contentRect.width) × \(filter.contentRect.height)，缩放 \(filter.pointPixelScale)，原图 \(image.width) × \(image.height)")
                    frames.append((screen,image,display))
                }
                guard let self,self.state.accepts(generation),!Task.isCancelled else{return}
                guard !frames.isEmpty else{throw NativeError("没有可截图的显示器")}
                for (screen,image,display) in frames {
                    let panel=CapturePanel(frame:screen.frame)
                    let view=ScreenshotCanvasView(image:image,frame:CGRect(origin:.zero,size:screen.frame.size),recording:recording)
                    view.shell=self.preference("capture.shell");view.systemAudio=self.recordPreference("systemAudio",fallback:false);view.microphone=self.recordPreference("microphone",fallback:false);view.clicks=self.recordPreference("showClicks",fallback:true)
                    let primaryTop=NSScreen.screens.first?.frame.maxY ?? 0
                    let windowInfo=(CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],kCGNullWindowID) as? [[String:Any]]) ?? []
                    let order=windowInfo.compactMap {($0[kCGWindowNumber as String] as? NSNumber)?.uint32Value}
                    let ordered=content.windows.sorted { (order.firstIndex(of:$0.windowID) ?? Int.max)<(order.firstIndex(of:$1.windowID) ?? Int.max) }
                    view.windows=ordered.filter{$0.windowLayer==0 && $0.frame.width>30 && $0.frame.height>20 && (!recording || $0.owningApplication?.processID != ProcessInfo.processInfo.processIdentifier)}.compactMap {w in
                        let global=CGRect(x:w.frame.minX,y:primaryTop-w.frame.maxY,width:w.frame.width,height:w.frame.height)
                        let r=global.intersection(screen.frame);return r.isNull ? nil:r.offsetBy(dx:-screen.frame.minX,dy:-screen.frame.minY)
                    }
                    view.onPreference={ [weak self] key,value in self?.savePreference(key,value:value) }
                    view.onAction={ [weak self] action,view in guard let self,self.state.accepts(generation) else{return};self.perform(action,view:view,screen:screen,display:display,generation:generation) }
                    panel.contentView=view;self.panels.append(panel)
                }
                Self.presentPanels(self.panels,mouseLocation:NSEvent.mouseLocation)
                self.onDiagnostic?("截图覆盖窗就绪：\(self.panels.count) 个，键盘窗口 \(self.panels.filter(\.isKeyWindow).count) 个，总耗时 \(Int((ProcessInfo.processInfo.systemUptime-startedAt)*1000)) 毫秒")
                self.task=nil
            } catch {
                guard let self,self.state.accepts(generation) else{return};self.cancel();self.onNotice?("无法开始捕获：\(error.localizedDescription)。请在系统设置中检查屏幕录制权限。")
            }
        }
    }
    static func presentPanels(_ panels:[CapturePanel],mouseLocation:CGPoint) {
        guard let keyPanel=panels.first(where:{$0.frame.contains(mouseLocation)}) ?? panels.first else{return}
        NSApp.unhideWithoutActivation()
        for panel in panels {panel.contentView?.layoutSubtreeIfNeeded();panel.displayIfNeeded();panel.orderFrontRegardless()}
        keyPanel.makeKeyAndOrderFront(nil);keyPanel.makeFirstResponder(keyPanel.contentView)
    }
    private func recordPreference(_ field:String,fallback:Bool)->Bool {
        guard let raw=try? database.value("capture.record.preferences"),let data=raw.data(using:.utf8),let values=(try? JSONSerialization.jsonObject(with:data)) as? [String:Any] else{return fallback};return values[field] as? Bool ?? fallback
    }
    private func savePreference(_ key:String,value:Bool) {
        do {
            if key=="shell" {try database.set(value ? "true":"false",for:"capture.shell");return}
            var values:[String:Any]=[:]
            if let raw=try database.value("capture.record.preferences"),let data=raw.data(using:.utf8) {values=(try? JSONSerialization.jsonObject(with:data)) as? [String:Any] ?? [:]}
            values[key]=value;let data=try JSONSerialization.data(withJSONObject:values);try database.set(String(decoding:data,as:UTF8.self),for:"capture.record.preferences")
        }catch {onNotice?("无法保存截图偏好：\(error.localizedDescription)")}
    }
    private func perform(_ action:String,view:ScreenshotCanvasView,screen:NSScreen,display:SCDisplay,generation:UInt64) {
        if action=="取消" {cancel();return}
        guard longShot == nil else { return }
        if action=="开始录制" {
            let region=view.selection,options=RecordingController.Options(systemAudio:view.systemAudio,microphone:view.microphone,showClicks:view.clicks)
            releasePanels()
            let recorder=RecordingController();self.recorder=recorder
            recorder.onFinish={ [weak self,weak recorder] url,error in
                guard let self,self.recorder === recorder else{return};self.recorder=nil;self.state.cancel();self.onRecordingStateChange?(false)
                if let error {self.onNotice?("录屏失败：\(error)")};if let url {self.showRecordingResult(url)}
            }
            onRecordingStateChange?(true)
            recorder.start(displayID:display.displayID,region:region,screenFrame:screen.frame,options:options);return
        }
        if action=="长截图" {
            let region = view.selection
            guard region.width >= 20, region.height >= 20 else {
                view.selectionNotice = "长截图选区太小，请重新框选"
                return
            }
            view.selectionNotice = "正在准备长截图…"
            let long=LongCaptureController(displayID:display.displayID,region:region,screenFrame:screen.frame)
            longShot = long
            long.onReady = { [weak self] in self?.releasePanels() }
            long.onError = { [weak view] message in view?.selectionNotice = message }
            long.onDiagnostic = onDiagnostic
            long.onPreview = { [weak self, weak long] in
                guard let self, let long, self.longShot === long else { return }
                self.longPreview?.cancel()
                self.longPreview = long
                self.longShot = nil
                self.state.cancel()
            }
            long.onFinish = { [weak self, weak long] in
                guard let self, let long else { return }
                if self.longPreview === long { self.longPreview = nil }
                if self.longShot === long {
                    self.longShot = nil
                    if self.panels.isEmpty { self.state.cancel() }
                }
            }
            long.start()
            return
        }
        guard let image=view.export(includeShell:action != "贴图") else{onNotice?("请先选择截图区域");return}
        switch action {
        case "复制":CaptureExport.copy(image);cancel()
        case "保存":CaptureExport.save(image,window:view.window) { [weak self] saved in guard let self,self.state.acceptsSaveCompletion(saved,generation:generation) else{return};self.cancel() }
        case "贴图":let pin=PinController(image:image,frame:view.pinFrame(for:image,on:screen.frame));pins.append(pin);pin.onClose={ [weak self,weak pin] in self?.pins.removeAll{$0 === pin} };pin.show();cancel()
        default:break
        }
    }
    private func releasePanels(){for panel in panels {if let sheet=panel.attachedSheet {panel.endSheet(sheet,returnCode:.cancel)};(panel.contentView as? ScreenshotCanvasView)?.releaseResources();panel.contentView=nil;panel.close()};panels.removeAll()}
    private var resultPanel:NSPanel?
    private func showRecordingResult(_ url:URL) {
        resultPanel?.close()
        let panel=CapturePanel(frame:CGRect(x:0,y:0,width:500,height:124));panel.level = .floating;panel.hasShadow=true
        panel.contentView=RecordingResultView(url:url);panel.center();panel.makeKeyAndOrderFront(nil);resultPanel=panel
    }
}
