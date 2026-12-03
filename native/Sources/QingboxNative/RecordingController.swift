import AppKit
import AVFoundation
import ScreenCaptureKit
import QingboxCore

@MainActor final class RecordingController:NSObject {
    struct Options {var systemAudio:Bool;var microphone:Bool;var showClicks:Bool}
    var onFinish:((URL?,String?)->Void)?
    var onStoppedForTermination:(()->Void)?
    private var stream:SCStream?,output:SCRecordingOutput?
    private var startTask:Task<Void,Never>?
    private var lifecycle=CaptureRecordingLifecycle()
    private var stopRequested=false,finished=false,started=false
    private var outputError:String?
    private var url:URL?
    private var control:CapturePanel?,border:CapturePanel?
    private var timer:Timer?,startedAt:Date?
    private var timeLabel:NSTextField?
    private var observers:[NSObjectProtocol]=[]
    func start(displayID:CGDirectDisplayID,region:CGRect,screenFrame:CGRect,options:Options) {
        startTask=Task { [weak self] in
            guard let self else{return}
            do {
                if options.microphone {
                    let allowed=await AVCaptureDevice.requestAccess(for:.audio)
                    guard allowed else {throw NativeError("麦克风访问未获授权")}
                }
                if self.stopRequested {self.finish(url:nil,error:nil);return}
                let content=try await SCShareableContent.excludingDesktopWindows(false,onScreenWindowsOnly:true)
                guard let display=content.displays.first(where:{$0.displayID==displayID}) else {throw NativeError("录制显示器已断开")}
                let apps=content.applications.filter{$0.processID==ProcessInfo.processInfo.processIdentifier}
                guard !apps.isEmpty else{throw NativeError("无法取得轻匣应用过滤器，录屏不能开始")}
                let filter=SCContentFilter(display:display,excludingApplications:apps,exceptingWindows:[])
                let config=SCStreamConfiguration(),scale=CGFloat(CGDisplayPixelsWide(display.displayID))/screenFrame.width
                config.sourceRect=CGRect(x:region.minX,y:screenFrame.height-region.maxY,width:region.width,height:region.height)
                config.width=max(2,Int(region.width*scale)/2*2);config.height=max(2,Int(region.height*scale)/2*2)
                config.minimumFrameInterval=CMTime(value:1,timescale:30);config.pixelFormat=kCVPixelFormatType_32BGRA;config.captureDynamicRange = .SDR
                config.showsCursor=true;config.showMouseClicks=options.showClicks;config.capturesAudio=options.systemAudio;config.excludesCurrentProcessAudio=true;config.captureMicrophone=options.microphone
                let desktop=FileManager.default.urls(for:.desktopDirectory,in:.userDomainMask).first!
                let date=DateFormatter();date.dateFormat="yyyy-MM-dd HH.mm.ss"
                let url=desktop.appendingPathComponent("轻匣录屏 \(date.string(from:Date()))-\(UUID().uuidString.prefix(6)).mp4")
                self.url=url
                let outputConfig=SCRecordingOutputConfiguration();outputConfig.outputURL=url;outputConfig.videoCodecType = .h264;outputConfig.outputFileType = .mp4
                let output=SCRecordingOutput(configuration:outputConfig,delegate:self)
                let stream=SCStream(filter:filter,configuration:config,delegate:self)
                self.output=output;self.stream=stream;try stream.addRecordingOutput(output)
                if self.stopRequested {self.lifecycle.outputDidEnd();self.lifecycle.streamDidEnd();self.finish(url:nil,error:nil);return}
                self.showControls(region:region.offsetBy(dx:screenFrame.minX,dy:screenFrame.minY))
                try await stream.startCapture()
                self.startTask=nil;self.lifecycle.captureCompleted();self.completeIfReady()
                if self.stopRequested || self.lifecycle.stopRequested {self.stop()}
            }catch {
                self.startTask=nil;self.lifecycle.captureCompleted()
                if self.started {self.outputError=error.localizedDescription;self.completeIfReady();self.stop()}
                else {
                    if let stream=self.stream,let output=self.output {try? stream.removeRecordingOutput(output)}
                    self.finish(url:nil,error:error.localizedDescription)
                }
            }
        }
    }
    func stop() {
        stopRequested=true
        guard startTask==nil,let stream,!finished,lifecycle.requestStop() else{return}
        timeLabel?.stringValue="正在保存…"
        Task { [weak self] in
            do {try await stream.stopCapture();self?.lifecycle.stopCompleted(success:true);self?.completeIfReady()}
            catch {
                guard let self else{return};self.lifecycle.stopCompleted(success:false);self.timeLabel?.stringValue="停止失败，请重试";self.completeIfReady()
            }
        }
    }
    private func completeIfReady(){if lifecycle.takeCompletion() {finish(url:outputError==nil ? url:nil,error:outputError)}}
    private func finish(url:URL?,error:String?) {
        guard !finished else{return};finished=true;timer?.invalidate();timer=nil
        for observer in observers {NotificationCenter.default.removeObserver(observer);NSWorkspace.shared.notificationCenter.removeObserver(observer)};observers.removeAll()
        control?.close();control?.contentView=nil;control=nil;border?.close();border=nil
        stream=nil;output=nil;startTask=nil
        let callback=onFinish;onFinish=nil;callback?(url,error)
        let terminate=onStoppedForTermination;onStoppedForTermination=nil;terminate?()
    }
    private func showControls(region:CGRect) {
        let panel=CapturePanel(frame:CGRect(x:region.midX-130,y:region.minY-55,width:260,height:44));panel.level = .floating
        if panel.frame.minY < (NSScreen.screens.map(\.frame.minY).min() ?? 0) {panel.setFrameOrigin(CGPoint(x:region.midX-130,y:region.minY+10))}
        let label=Theme.label("准备录屏…",size:14,weight:.medium);timeLabel=label
        label.textColor=CaptureVisual.ink;label.font = .monospacedDigitSystemFont(ofSize:14,weight:.semibold)
        let indicator=NSView(frame:CGRect(x:0,y:0,width:9,height:9));indicator.wantsLayer=true;indicator.layer?.cornerRadius=4.5;indicator.layer?.backgroundColor=CaptureVisual.recordAction.cgColor;indicator.widthAnchor.constraint(equalToConstant:9).isActive=true;indicator.heightAnchor.constraint(equalToConstant:9).isActive=true
        let stop=CaptureVisual.button("停止录制",symbol:"stop.fill",caption:"停止",width:76,target:self,action:#selector(stopAction));stop.actionColor=CaptureVisual.recordAction
        let stack=CaptureVisual.bar([indicator,label,stop],height:44,radius:22);stack.spacing=10;stack.edgeInsets=NSEdgeInsets(top:6,left:14,bottom:6,right:6)
        panel.contentView=stack;panel.backgroundColor = .clear;panel.makeKeyAndOrderFront(nil);control=panel
        let border=CapturePanel(frame:region.insetBy(dx:-2,dy:-2));border.ignoresMouseEvents=true;border.contentView=RecordingBorderView(frame:CGRect(origin:.zero,size:border.frame.size));border.orderFrontRegardless();self.border=border
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName:NSWorkspace.willSleepNotification,object:nil,queue:.main){[weak self] _ in Task{@MainActor in self?.stop()}})
        observers.append(NotificationCenter.default.addObserver(forName:NSApplication.didChangeScreenParametersNotification,object:nil,queue:.main){[weak self] _ in Task{@MainActor in self?.stop()}})
    }
    @objc private func stopAction(){stop()}
}
extension RecordingController:SCRecordingOutputDelegate,SCStreamDelegate {
    nonisolated func recordingOutputDidStartRecording(_ recordingOutput:SCRecordingOutput) {
        Task{@MainActor [weak self] in guard let self,!self.finished else{return};self.started=true;self.lifecycle.recordingStarted();self.startedAt=Date();self.timer=Timer.scheduledTimer(withTimeInterval:0.5,repeats:true){[weak self] _ in Task{@MainActor in guard let self else{return};let seconds=Int(Date().timeIntervalSince(self.startedAt ?? Date()));self.timeLabel?.stringValue=String(format:"%02d:%02d",seconds/60,seconds%60)}}}
    }
    nonisolated func recordingOutputDidFinishRecording(_ recordingOutput:SCRecordingOutput) {Task{@MainActor [weak self] in self?.lifecycle.outputDidEnd();self?.stop();self?.completeIfReady()}}
    nonisolated func recordingOutput(_ recordingOutput:SCRecordingOutput,didFailWithError error:Error) {Task{@MainActor [weak self] in self?.lifecycle.outputDidEnd();self?.outputError=error.localizedDescription;self?.stop();self?.completeIfReady()}}
    nonisolated func stream(_ stream:SCStream,didStopWithError error:Error) {Task{@MainActor [weak self] in self?.lifecycle.streamDidEnd();self?.outputError=error.localizedDescription;self?.completeIfReady()}}
}
@MainActor private final class RecordingBorderView:NSView {
    override func draw(_ dirtyRect:NSRect){CaptureVisual.record.setStroke();let path=NSBezierPath(roundedRect:bounds.insetBy(dx:1,dy:1),xRadius:4,yRadius:4);path.lineWidth=2;path.stroke()}
}
@MainActor final class RecordingResultView:NSView {
    let url:URL
    init(url:URL) {
        self.url=url;super.init(frame:CGRect(x:0,y:0,width:500,height:124));appearance=NSAppearance(named:.aqua)
        wantsLayer=true;layer?.backgroundColor=NSColor(calibratedRed:250/255,green:251/255,blue:250/255,alpha:0.98).cgColor
        layer?.cornerRadius=12;layer?.borderWidth=0.5;layer?.borderColor=NSColor.black.withAlphaComponent(0.14).cgColor
        let poster=NSView(frame:CGRect(x:12,y:24,width:120,height:76));poster.wantsLayer=true;poster.layer?.cornerRadius=6;poster.layer?.backgroundColor=NSColor(calibratedRed:21/255,green:24/255,blue:27/255,alpha:1).cgColor;addSubview(poster)
        let play=CaptureVisual.button("播放",symbol:"play.fill",target:self,action:#selector(playFile));play.actionColor=CaptureVisual.accent;play.frame=CGRect(x:44.5,y:23,width:31,height:30);poster.addSubview(play)
        let heading=Theme.label("录屏已保存",size:13,weight:.semibold);heading.textColor=CaptureVisual.ink;heading.frame=CGRect(x:144,y:91,width:300,height:18);addSubview(heading)
        let name=Theme.label(url.lastPathComponent,size:11);name.textColor=NSColor(calibratedWhite:0.4,alpha:1);name.lineBreakMode = .byTruncatingMiddle;name.frame=CGRect(x:144,y:71,width:330,height:16);addSubview(name)
        let meta=Theme.label("MP4 · H.264 · 30 fps",size:11);meta.textColor=NSColor(calibratedWhite:0.58,alpha:1);meta.frame=CGRect(x:144,y:52,width:330,height:16);addSubview(meta)
        let actions:[(String,String,Selector)]=[("复制","doc.on.doc",#selector(copyFile)),("访达","folder",#selector(reveal)),("废纸篓","trash",#selector(trashFile))]
        for (index,item) in actions.enumerated() {let button=CaptureVisual.button(item.0,symbol:item.1,caption:item.0,width:83,target:self,action:item.2);button.frame=CGRect(x:144+index*87,y:14,width:83,height:30);addSubview(button)}
        let close=CaptureVisual.button("关闭",symbol:"xmark",width:24,target:self,action:#selector(closeCard));close.frame=CGRect(x:464,y:88,width:24,height:30);addSubview(close)
    }
    required init?(coder:NSCoder){fatalError("不支持归档")}
    @objc private func closeCard(){window?.close()}
    @objc private func playFile(){NSWorkspace.shared.open(url)}
    @objc private func copyFile(){NSPasteboard.general.clearContents();NSPasteboard.general.writeObjects([url as NSURL])}
    @objc private func reveal(){NSWorkspace.shared.activateFileViewerSelecting([url])}
    @objc private func trashFile(){do {try FileManager.default.trashItem(at:url,resultingItemURL:nil);window?.close()}catch {let alert=NSAlert(error:error);alert.messageText="无法移入废纸篓";if let window{alert.window.level=NSWindow.Level(rawValue:window.level.rawValue+1);alert.beginSheetModal(for:window)}else{alert.runModal()}}}
}
