import AppKit
import ScreenCaptureKit
import QingboxCore

struct LongCaptureProgress:Sendable {
    let height:Int
    let limited:Bool
    let message:String?
    let thumbnail:CGImage?
}
/// 可变行块只能从此 actor 访问，主线程只接收轻量进度和最终唯一缓冲。
actor LongCaptureWorker {
    private var stitcher:CaptureStitcher?
    func append(_ frame:CaptureRaster, scrollbarPixels: Int) -> LongCaptureProgress? {
        guard !Task.isCancelled else { return nil }
        let previousHeight = stitcher?.height
        if let stitcher {
            _ = stitcher.append(frame, ignoringRight: scrollbarPixels)
        } else {
            stitcher = CaptureStitcher(first:frame)
        }
        guard let stitcher else { return nil }
        var thumbnail:CGImage?
        if previousHeight != stitcher.height {
            let raster = stitcher.thumbnail(maxWidth:720,maxHeight:1080)
            thumbnail = LongCaptureController.cgImage(raster)
        }
        return LongCaptureProgress(height:stitcher.height,limited:stitcher.limited,message:stitcher.limitReason,thumbnail:thumbnail)
    }
    func finish()->CapturePixelBuffer? {
        defer {stitcher=nil}
        return stitcher?.consumePixelBuffer()
    }
    func release(){stitcher=nil}
}

@MainActor final class LongCaptureController:NSObject,NSWindowDelegate {
    var onReady: (() -> Void)?
    var onPreview: (() -> Void)?
    var onFinish:(()->Void)?
    var onError:((String)->Void)?
    var onDiagnostic: ((String) -> Void)?
    private let displayID:CGDirectDisplayID,region:CGRect,screenFrame:CGRect
    private var task:Task<Void,Never>?
    private var worker:Task<LongCaptureProgress?,Never>?
    private let engine=LongCaptureWorker()
    private var panel:CapturePanel?
    private var outline:CapturePanel?
    private var preview:NSPanel?
    private var result:CGImage?
    private var active=true
    private var finishing=false
    private var status:NSTextField?
    private var livePreview:NSImageView?
    private var finishButton:NSButton?
    init(displayID:CGDirectDisplayID,region:CGRect,screenFrame:CGRect){self.displayID=displayID;self.region=region;self.screenFrame=screenFrame;super.init()}
    func start() {
        task=Task { [weak self] in
            guard let self else{return}
            var captured = false
            var lastPreviewHeight:Int?
            do {
                let content=try await SCShareableContent.excludingDesktopWindows(false,onScreenWindowsOnly:true)
                guard let display=content.displays.first(where:{$0.displayID==self.displayID}) else{throw NativeError("长截图显示器已断开")}
                let apps = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
                guard !apps.isEmpty else { throw NativeError("无法排除轻匣的截图窗口，请重试") }
                let filter=SCContentFilter(display:display,excludingApplications:apps,exceptingWindows:[])
                let scale = Self.captureScale(for: self.region.size, nativeScale: CGFloat(filter.pointPixelScale))
                let config=CaptureResolution.configuration(pointSize:self.region.size,pixelScale:scale)
                config.sourceRect=CGRect(x:self.region.minX,y:self.screenFrame.height-self.region.maxY,width:self.region.width,height:self.region.height)
                config.showsCursor=false
                config.colorSpaceName = CGColorSpace.sRGB
                let downsampled = scale < CGFloat(filter.pointPixelScale)
                if downsampled {
                    self.onDiagnostic?("长截图选区已降采样以控制内存")
                }

                while self.active && !Task.isCancelled {
                    if self.finishing { await self.showPreview(); return }
                    let image=try await SCScreenshotManager.captureImage(contentFilter:filter,configuration:config)
                    guard self.active,!Task.isCancelled else{return}
                    let engine=self.engine
                    let worker=Task.detached(priority:.userInitiated) {
                        guard !Task.isCancelled, let frame=Self.raster(image) else { return nil as LongCaptureProgress? }
                        return await engine.append(frame, scrollbarPixels: Int((16 * scale).rounded()))
                    }
                    self.worker=worker
                    let progress=await worker.value;self.worker=nil
                    guard self.active,!Task.isCancelled else{return}
                    guard let progress else { throw NativeError("无法读取选区画面，请重试") }
                    if !captured {
                        captured = true
                        self.showControls()
                        self.onReady?()
                        self.onDiagnostic?("长截图首帧：\(image.width) × \(image.height)")
                    }
                    if let image = progress.thumbnail {
                        self.livePreview?.image = NSImage(cgImage:image,size:CGSize(width:image.width,height:image.height))
                        self.livePreview?.needsDisplay = true
                        if let lastPreviewHeight, lastPreviewHeight != progress.height {
                            self.onDiagnostic?("长截图实时预览已刷新：\(lastPreviewHeight) → \(progress.height) 像素")
                        }
                        lastPreviewHeight = progress.height
                    }
                    let detail = downsampled ? " · 大选区已缩放" : ""
                    self.status?.stringValue=progress.message ?? "在框内慢慢滚动 · \(progress.height) 像素\(detail)"
                    if progress.limited { self.finishing=true; self.finishButton?.isEnabled=false }
                    if self.finishing { await self.showPreview(message: progress.message); return }
                    try await Task.sleep(for:.milliseconds(200))
                }
            }catch {
                guard self.active,!Task.isCancelled else { return }
                self.onDiagnostic?("长截图截取失败：\(error.localizedDescription)")
                if captured {
                    await self.showPreview(message: "截取已中断，以下是已拼接的内容")
                } else {
                    self.onError?("长截图无法开始：\(error.localizedDescription)")
                    self.cancel()
                }
            }
        }
    }
    static func captureScale(for size: CGSize, nativeScale: CGFloat) -> CGFloat {
        let maxPixels = CaptureStitcher.pixelByteLimit / 16
        if Int((size.width * nativeScale).rounded()) * Int((size.height * nativeScale).rounded()) <= maxPixels {
            return nativeScale
        }
        // 为行块和匹配帧预留内存，尺寸取整后也不超过单帧预算。
        return min(nativeScale, sqrt(CGFloat(maxPixels) / ((size.width + 1) * (size.height + 1))))
    }
    private func showControls() {
        let global = region.offsetBy(dx: screenFrame.minX, dy: screenFrame.minY)
        let outline = CapturePanel(frame: global.insetBy(dx:-2,dy:-2))
        outline.ignoresMouseEvents = true
        let border = NSView()
        border.wantsLayer = true
        border.layer?.borderWidth = 2
        border.layer?.borderColor = CaptureVisual.selection.cgColor
        outline.contentView = border
        outline.orderFrontRegardless()
        self.outline = outline

        let gap:CGFloat = 8, barHeight:CGFloat = 42
        let space = screenFrame.insetBy(dx:gap,dy:gap)
        let width = min(max(244, global.width * 0.45), 360, space.width)
        let height = min(max(160, global.height) + barHeight + gap, space.height)
        let right = global.maxX + gap, left = global.minX - gap - width
        let x:CGFloat
        if right + width <= space.maxX { x = right }
        else if left >= space.minX { x = left }
        else { x = min(max(global.maxX - width - gap, space.minX), space.maxX - width) }
        let y = min(max(global.maxY - height, space.minY), space.maxY - height)
        let panel = CapturePanel(frame: CGRect(x:x,y:y,width:width,height:height))
        panel.title = "长截图"
        let label = Theme.label("在框内慢慢滚动",size:12)
        label.lineBreakMode = .byTruncatingTail
        label.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
        status = label
        let cancel = CaptureVisual.button("取消",caption:"取消",width:48,target:self,action:#selector(cancelAction))
        let finish = CaptureVisual.button("完成",caption:"完成",width:48,target:self,action:#selector(finishAction))
        finish.actionColor = CaptureVisual.accent
        finishButton = finish
        let stack = CaptureVisual.bar([label,CaptureVisual.separator(),cancel,finish],height:barHeight)
        stack.edgeInsets = NSEdgeInsets(top:6,left:10,bottom:6,right:6)
        let imageView = NSImageView()
        imageView.imageAlignment = .alignTop
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.setAccessibilityLabel("长截图实时预览")
        imageView.wantsLayer = true
        imageView.layer?.backgroundColor = NSColor(calibratedWhite:0.94,alpha:1).cgColor
        imageView.layer?.cornerRadius = 6
        imageView.layer?.masksToBounds = true
        let root = NSView(frame:CGRect(x:0,y:0,width:width,height:height))
        root.addSubview(imageView); root.addSubview(stack)
        imageView.translatesAutoresizingMaskIntoConstraints=false; stack.translatesAutoresizingMaskIntoConstraints=false
        NSLayoutConstraint.activate([
            imageView.topAnchor.constraint(equalTo:root.topAnchor),
            imageView.leadingAnchor.constraint(equalTo:root.leadingAnchor),
            imageView.trailingAnchor.constraint(equalTo:root.trailingAnchor),
            imageView.bottomAnchor.constraint(equalTo:stack.topAnchor,constant:-gap),
            stack.leadingAnchor.constraint(equalTo:root.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo:root.trailingAnchor),
            stack.bottomAnchor.constraint(equalTo:root.bottomAnchor),
        ])
        panel.contentView = root
        livePreview = imageView
        self.panel = panel
        panel.makeKeyAndOrderFront(nil)
    }
    @objc private func finishAction(){finishing=true;finishButton?.isEnabled=false;status?.stringValue="正在合成长图…"}
    @objc private func cancelAction(){cancel()}
    func cancel() {
        guard active else { return }
        active = false
        worker?.cancel(); worker = nil
        task?.cancel(); task = nil
        let engine = engine
        Task { await engine.release() }
        closeControls()
        if let preview, let sheet = preview.attachedSheet { preview.endSheet(sheet,returnCode:.cancel) }
        preview?.delegate = nil; preview?.close(); preview = nil
        result = nil
        let completion = onFinish
        onFinish = nil; onError = nil; onReady = nil; onPreview = nil; onDiagnostic = nil
        completion?()
    }
    private func closeControls() {
        panel?.close(); panel = nil
        outline?.close(); outline = nil
        status = nil; finishButton = nil; livePreview = nil
    }
    private func showPreview(message: String? = nil) async {
        finishing = true
        finishButton?.isEnabled = false
        guard let pixels=await engine.finish(),active,!Task.isCancelled,let image=Self.cgImage(pixels) else{cancel();return}
        task = nil
        closeControls()
        result=image
        let panel=NSPanel(contentRect:CGRect(x:0,y:0,width:700,height:700),styleMask:[.titled,.closable,.resizable,.nonactivatingPanel],backing:.buffered,defer:false)
        panel.title="长截图预览 · \(image.width) × \(image.height)"
        panel.isReleasedWhenClosed=false;panel.delegate=self
        panel.isFloatingPanel=true;panel.hidesOnDeactivate=false
        panel.collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary]
        panel.minSize=CGSize(width:320,height:240)
        let root=NSView();let scroll=LongCapturePreview(image:image)
        let copy=NSButton(title:"复制",target:self,action:#selector(copyImage)),save=NSButton(title:"保存",target:self,action:#selector(saveImage)),close=NSButton(title:"关闭",target:self,action:#selector(cancelAction));let buttons=Theme.stack([copy,save,close],vertical:false)
        if let message { buttons.insertArrangedSubview(Theme.label(message,size:12),at:0) }
        copy.keyEquivalent="\r";save.keyEquivalent="s";save.keyEquivalentModifierMask = .command
        root.addSubview(scroll);root.addSubview(buttons);scroll.translatesAutoresizingMaskIntoConstraints=false;buttons.translatesAutoresizingMaskIntoConstraints=false
        NSLayoutConstraint.activate([scroll.topAnchor.constraint(equalTo:root.topAnchor),scroll.leadingAnchor.constraint(equalTo:root.leadingAnchor),scroll.trailingAnchor.constraint(equalTo:root.trailingAnchor),scroll.bottomAnchor.constraint(equalTo:buttons.topAnchor,constant:-8),buttons.centerXAnchor.constraint(equalTo:root.centerXAnchor),buttons.bottomAnchor.constraint(equalTo:root.bottomAnchor,constant:-12)])
        panel.contentView=root
        panel.center()
        if let screen=NSScreen.screens.first(where:{$0.frame == screenFrame}) {
            let frame=screen.visibleFrame,size=panel.frame.size
            panel.setFrameOrigin(CGPoint(x:frame.midX-size.width/2,y:frame.midY-size.height/2))
        }
        preview=panel
        panel.makeKeyAndOrderFront(nil)
        onDiagnostic?("长截图预览：\(image.width) × \(image.height)")
        onPreview?()
    }
    @objc private func copyImage(){if let result {CaptureExport.copy(result);cancel()}}
    @objc private func saveImage(){if let result {CaptureExport.save(result,window:preview){[weak self] saved in if saved {self?.cancel()}}}}
    func windowWillClose(_ notification:Notification){preview=nil;cancel()}
    nonisolated static func raster(_ image:CGImage)->CaptureRaster? {
        var bytes=[UInt8](repeating:0,count:image.width*image.height*4)
        let ok=bytes.withUnsafeMutableBytes {p->Bool in guard let ctx=CGContext(data:p.baseAddress,width:image.width,height:image.height,bitsPerComponent:8,bytesPerRow:image.width*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else{return false};ctx.draw(image,in:CGRect(x:0,y:0,width:image.width,height:image.height));return true}
        return ok ? CaptureRaster(width:image.width,height:image.height,rgba:bytes):nil
    }
    nonisolated static func cgImage(_ pixels:CapturePixelBuffer)->CGImage? {
        let owner=Unmanaged.passRetained(pixels)
        guard let provider=CGDataProvider(dataInfo:owner.toOpaque(),data:pixels.bytes,size:pixels.byteCount,releaseData:{context,_,_ in
            if let context {Unmanaged<CapturePixelBuffer>.fromOpaque(context).release()}
        }) else {owner.release();return nil}
        return CGImage(width:pixels.width,height:pixels.height,bitsPerComponent:8,bitsPerPixel:32,bytesPerRow:pixels.width*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGBitmapInfo(rawValue:CGImageAlphaInfo.premultipliedLast.rawValue),provider:provider,decode:nil,shouldInterpolate:false,intent:.defaultIntent)
    }
    nonisolated static func cgImage(_ frame:CaptureRaster)->CGImage? {
        let pixels=CapturePixelBuffer(width:frame.width,height:frame.height)
        frame.rgba.withUnsafeBytes {source in pixels.bytes.copyMemory(from:source.baseAddress!,byteCount:source.count)}
        return cgImage(pixels)
    }
}

@MainActor private final class LongCaptureImageView: NSImageView {
    override var isFlipped: Bool { true }
}

@MainActor final class LongCapturePreview: NSScrollView {
    private let imageSize: CGSize
    init(image: CGImage) {
        imageSize = CGSize(width:image.width,height:image.height)
        super.init(frame:.zero)
        hasVerticalScroller = true
        scrollerStyle = .overlay
        let view = LongCaptureImageView()
        view.image = NSImage(cgImage:image,size:imageSize)
        view.imageScaling = .scaleProportionallyUpOrDown
        documentView = view
    }
    required init?(coder: NSCoder) { fatalError("不支持归档初始化") }
    override func tile() {
        super.tile()
        guard let documentView, contentSize.width > 0 else { return }
        let width = min(imageSize.width,contentSize.width)
        let size = CGSize(width:width,height:width * imageSize.height / imageSize.width)
        if documentView.frame.size != size { documentView.setFrameSize(size) }
    }
}
