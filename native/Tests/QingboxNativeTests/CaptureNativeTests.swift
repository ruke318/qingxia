import Testing
import AppKit
import QingboxCore
@testable import QingboxNative

@Suite("截图原生资源与导出") @MainActor struct CaptureNativeTests {
    private func image()->CGImage {
        let ctx=CGContext(data:nil,width:200,height:100,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(NSColor.red.cgColor);ctx.fill(CGRect(x:0,y:0,width:200,height:50))
        ctx.setFillColor(NSColor.blue.cgColor);ctx.fill(CGRect(x:0,y:50,width:200,height:50))
        return ctx.makeImage()!
    }
    @Test("双倍像素选区导出保留上方颜色") func exportPixels() {
        let canvas=ScreenshotCanvasView(image:image(),frame:CGRect(x:0,y:0,width:100,height:50),recording:false)
        canvas.selection=CGRect(x:10,y:25,width:40,height:25)
        let output=canvas.export()!
        #expect(output.width==80);#expect(output.height==50)
        let raster=LongCaptureController.raster(output)!
        #expect(raster.rgba[2]>240);#expect(raster.rgba[0]<10)
    }
    @Test("释放清空图像与业务闭包") func release() {
        let canvas=ScreenshotCanvasView(image:image(),frame:CGRect(x:0,y:0,width:100,height:50),recording:false)
        canvas.onAction={_,_ in};canvas.onPreference={_,_ in};canvas.releaseResources()
        #expect(canvas.image==nil);#expect(canvas.onAction==nil);#expect(canvas.onPreference==nil)
    }
    @Test("外壳增加边距和标题栏而保留像素") func shell() {
        let output=CaptureExport.withShell(image())!
        #expect(output.width==236);#expect(output.height==164)
    }
    @Test("长图像素往返不翻转") func rasterRoundTrip() {
        let raster=LongCaptureController.raster(image())!
        let output=LongCaptureController.cgImage(raster)!
        let actual=LongCaptureController.raster(output)!
        let same = actual.rgba == raster.rgba; #expect(same)
    }
    @Test("双屏大选区可开始长截图并保持单帧内存预算") func longCaptureScale() {
        let large = CGSize(width:2560,height:1440)
        let scale = LongCaptureController.captureScale(for:large,nativeScale:2)
        let config = CaptureResolution.configuration(pointSize:large,pixelScale:scale)
        #expect(scale > 1 && scale < 2)
        #expect(config.width * config.height * 4 <= CaptureStitcher.pixelByteLimit / 4)
        #expect(LongCaptureController.captureScale(for:CGSize(width:800,height:600),nativeScale:2) == 2)
    }
    @Test("长图预览由顶部按窗口宽度显示，PNG 保持合成尺寸和像素顺序") func longPreview() throws {
        let width = 800, height = 1200
        let context = try #require(CGContext(data:nil,width:width,height:height,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(NSColor.blue.cgColor)
        context.fill(CGRect(x:0,y:600,width:width,height:600))
        context.setFillColor(NSColor.red.cgColor)
        context.fill(CGRect(x:0,y:0,width:width,height:600))
        let image = try #require(context.makeImage())
        let preview = LongCapturePreview(image:image)
        preview.frame = CGRect(x:0,y:0,width:300,height:200)
        preview.tile()
        let document = try #require(preview.documentView)
        #expect(document.isFlipped)
        #expect(document.frame.width == preview.contentSize.width)
        #expect(document.frame.height == document.frame.width * 1.5)
        #expect(preview.documentVisibleRect.minY == 0)
        let png = try #require(CaptureExport.png(image))
        let reopened = try #require(NSBitmapImageRep(data:png))
        #expect(reopened.pixelsWide == width && reopened.pixelsHigh == height)
        #expect(reopened.colorAt(x:20,y:20)?.blueComponent == 1)
        #expect(reopened.colorAt(x:20,y:height-20)?.redComponent == 1)
    }
    @Test("实时预览向两端拼接后仍显示已捕获的整张长图") func livePreviewShowsWholeImage() async throws {
        func frame(_ start: Int, height: Int = 80) -> CaptureRaster {
            var bytes = [UInt8]()
            for row in start..<(start + height) {
                for column in 0..<48 {
                    let value = UInt8((row * 71 + column * 37 + row * column * 13) % 251)
                    bytes += [value,value,value,255]
                }
            }
            return CaptureRaster(width:48,height:height,rgba:bytes)
        }
        let worker = LongCaptureWorker()
        for (start, top, height) in [(40,40,80), (60,40,100), (20,20,120)] {
            let progress = try #require(await worker.append(frame(start),scrollbarPixels:16))
            #expect(progress.height == height)
            let thumbnail = try #require(progress.thumbnail)
            let visible = try #require(LongCaptureController.raster(thumbnail))
            #expect(visible.height == height)
            let matchesWholeImage = visible.rgba == frame(top,height:height).rgba
            #expect(matchesWholeImage)
        }
        let unchanged = try #require(await worker.append(frame(20),scrollbarPixels:16))
        #expect(unchanged.height == 120)
        #expect(unchanged.thumbnail == nil)
    }
    private func event(_ kind:NSEvent.EventType,_ point:CGPoint,flags:NSEvent.ModifierFlags=[])->NSEvent {
        NSEvent.mouseEvent(with:kind,location:point,modifierFlags:flags,timestamp:0,windowNumber:0,context:nil,eventNumber:1,clickCount:1,pressure:1)!
    }
    @Test("鼠标抬起采用最终点并支持Shift吸附") func mouseFinalPoint() {
        let canvas=ScreenshotCanvasView(image:image(),frame:CGRect(x:0,y:0,width:100,height:50),recording:false)
        canvas.selection=canvas.bounds;canvas.tool = .line
        canvas.mouseDown(with:event(.leftMouseDown,CGPoint(x:10,y:10)))
        canvas.mouseUp(with:event(.leftMouseUp,CGPoint(x:70,y:20),flags:.shift))
        #expect(canvas.history.items.count==1)
        #expect(abs(canvas.history.items[0].points.last!.y-10)<0.001)
        #expect(canvas.history.items[0].points.last!.x>70)
    }
    @Test("步骤删除重排与移动可撤销") func annotationEditing() {
        var history=CaptureAnnotationHistory()
        for x:CGFloat in [10,40,70] {history.append(CaptureAnnotation(tool:.step,points:[CGPoint(x:x,y:10)],color:.red,width:3))}
        history.remove(at:1);#expect(history.items.count==2);#expect(history.stepNumber(at:1)==2)
        var moved=history.items;moved[1]=moved[1].translated(CGPoint(x:5,y:8));history.commit(moved)
        #expect(history.items[1].points[0]==CGPoint(x:75,y:18));history.undo();#expect(history.items[1].points[0]==CGPoint(x:70,y:10))
        history.undo();#expect(history.items.count==3);#expect(history.stepNumber(at:2)==3)
    }
    @Test("外壳外围透明，双倍尺度保持原图物理像素") func shellPixels() {
        let output=CaptureExport.withShell(image(),scale:2)!
        #expect(output.width==272);#expect(output.height==228)
        let raster=LongCaptureController.raster(output)!
        #expect(raster.rgba[3]<10)
        let content=output.cropping(to:CGRect(x:56,y:112,width:160,height:60))!
        let expected=LongCaptureController.raster(image().cropping(to:CGRect(x:20,y:20,width:160,height:60))!)!,actual=LongCaptureController.raster(content)!
        let same=expected.rgba==actual.rgba;#expect(same)
    }

    @Test("截图工具栏保持紧凑纯图标布局并保留完整无障碍与提示信息") func legacyToolbarLayout() throws {
        _ = NSApplication.shared
        let canvas=ScreenshotCanvasView(image:image(),frame:CGRect(x:0,y:0,width:1000,height:700),recording:false)
        let window=NSWindow(contentRect:canvas.bounds,styleMask:.borderless,backing:.buffered,defer:false)
        window.isReleasedWhenClosed=false;window.contentView=canvas
        canvas.selection=CGRect(x:130,y:150,width:740,height:400);canvas.tool = .rectangle
        canvas.mouseDown(with:event(.leftMouseDown,CGPoint(x:200,y:250)))
        canvas.mouseUp(with:event(.leftMouseUp,CGPoint(x:500,y:420)))
        canvas.layoutSubtreeIfNeeded()
        let bars=canvas.subviews.compactMap{$0 as? NSStackView}
        #expect(bars.count==2);#expect(bars[0].frame.height==38);#expect(bars[1].frame.height==34)
        #expect(bars[0].frame.width < 600)
        #expect(bars[0].frame.minX >= 8 && bars[0].frame.maxX <= canvas.bounds.width - 8)
        #expect(bars[1].frame.minX >= 8 && bars[1].frame.maxX <= canvas.bounds.width - 8)
        #expect(!bars.flatMap(\.arrangedSubviews).contains{$0 is NSPopUpButton})
        let buttons=bars[0].arrangedSubviews.compactMap{$0 as? CaptureToolbarButton}
        #expect(buttons.count == 16)
        for button in buttons {
            #expect(button.caption == nil)
            #expect(!(button.symbol ?? "").isEmpty)
            #expect(!(button.toolTip ?? "").isEmpty)
            #expect(!(button.accessibilityLabel() ?? "").isEmpty)
        }
        let byTitle = Dictionary(uniqueKeysWithValues: buttons.map { ($0.title, $0) })
        #expect(byTitle["模糊"]?.symbol == "checkerboard.rectangle")
        #expect(byTitle["外壳"]?.symbol == "macwindow")
        #expect(byTitle["外壳"]?.accessibilityLabel() == "窗口外壳")
        #expect(byTitle["长截图"]?.symbol == "rectangle.expand.vertical")
        #expect(byTitle["保存"]?.symbol == "arrow.down.to.line")
        #expect(byTitle["长截图"]?.symbol != byTitle["保存"]?.symbol)
        #expect(byTitle["复制"]?.actionColor != nil)
        #expect(byTitle["撤销"]?.isEnabled == true)
        #expect(byTitle["重做"]?.isEnabled == false)
        #expect(byTitle["长截图"]?.isEnabled == false)
        #expect(byTitle["撤销"]?.toolTip == "撤销（⌘Z）")
        #expect(byTitle["保存"]?.toolTip == "保存（⌘S）")
        #expect(byTitle["复制"]?.toolTip == "复制到剪贴板（回车 / ⌘C）")
        let bitmap=canvas.bitmapImageRepForCachingDisplay(in:canvas.bounds)!
        canvas.cacheDisplay(in:canvas.bounds,to:bitmap)
        let file=URL(fileURLWithPath:"/private/tmp/qingbox-capture-style.png")
        try bitmap.representation(using:.png,properties:[:])!.write(to:file)
        canvas.releaseResources();window.contentView=nil;window.close()
    }

    @Test("悬停按钮即时显示浮层中文提示与快捷键，并在边缘自动防溢出") func toolbarHoverTooltipAndClamping() throws {
        _ = NSApplication.shared
        let canvas=ScreenshotCanvasView(image:image(),frame:CGRect(x:0,y:0,width:620,height:420),recording:false)
        let window=NSWindow(contentRect:canvas.bounds,styleMask:.borderless,backing:.buffered,defer:false)
        window.isReleasedWhenClosed=false;window.contentView=canvas
        canvas.selection=CGRect(x:500,y:340,width:110,height:70);canvas.tool = .rectangle
        canvas.mouseDown(with:event(.leftMouseDown,CGPoint(x:510,y:350)))
        canvas.mouseUp(with:event(.leftMouseUp,CGPoint(x:590,y:395)))
        canvas.layoutSubtreeIfNeeded()
        let bars=canvas.subviews.compactMap{$0 as? NSStackView}
        #expect(bars.count == 2)
        #expect(bars[0].frame.minX >= 8 && bars[0].frame.maxX <= canvas.bounds.width - 8)
        #expect(bars[1].frame.minX >= 8 && bars[1].frame.maxX <= canvas.bounds.width - 8)
        let buttons=bars[0].arrangedSubviews.compactMap{$0 as? CaptureToolbarButton}
        let copyButton=try #require(buttons.first(where:{$0.title == "复制"}))
        let enter=NSEvent.enterExitEvent(with:.mouseEntered,location:.zero,modifierFlags:[],timestamp:0,windowNumber:window.windowNumber,context:nil,eventNumber:1,trackingNumber:1,userData:nil)!
        let exit=NSEvent.enterExitEvent(with:.mouseExited,location:.zero,modifierFlags:[],timestamp:0,windowNumber:window.windowNumber,context:nil,eventNumber:2,trackingNumber:1,userData:nil)!
        copyButton.mouseEntered(with:enter)
        let tip=try #require(canvas.tooltipView)
        #expect(!tip.isHidden)
        #expect(tip.displayText == "复制到剪贴板（回车 / ⌘C）")
        #expect(tip.frame.minX >= 8 && tip.frame.maxX <= canvas.bounds.width - 8)
        #expect(tip.frame.minY >= 8 && tip.frame.maxY <= canvas.bounds.height - 8)
        #expect(!tip.frame.intersects(bars[0].frame))
        #expect(!tip.frame.intersects(bars[1].frame))
        // 禁用的长截图按钮悬停时仍清晰说明原因
        let longButton=try #require(buttons.first(where:{$0.title == "长截图"}))
        #expect(!longButton.isEnabled)
        longButton.mouseEntered(with:enter)
        #expect(!tip.isHidden)
        #expect(tip.displayText == "撤销标注后可使用长截图")
        // 点击外壳开关后悬停提示即时更新状态
        var savedShell:Bool?
        canvas.onPreference={ key,value in if key == "shell" { savedShell = value } }
        let shellButton=try #require(buttons.first(where:{$0.title == "外壳"}))
        shellButton.mouseEntered(with:enter)
        #expect(tip.displayText.contains("未开启"))
        shellButton.performClick(nil)
        #expect(savedShell == true)
        #expect(!tip.isHidden)
        #expect(tip.displayText.contains("已开启"))
        let rebuiltShell=try #require(canvas.subviews.compactMap{$0 as? NSStackView}.first?.arrangedSubviews.compactMap{$0 as? CaptureToolbarButton}.first(where:{$0.title == "外壳"}))
        rebuiltShell.mouseExited(with:exit)
        #expect(tip.isHidden)
        canvas.releaseResources();window.contentView=nil;window.close()
    }

    @Test("开启外壳时贴图导出不含外壳且按物理像素 1:1 对齐") func pinExportExcludesShellAndAlignsToPixels() throws {
        let retinaCanvas=ScreenshotCanvasView(image:image(),frame:CGRect(x:0,y:0,width:100,height:50),recording:false)
        retinaCanvas.shell=true
        retinaCanvas.selection=CGRect(x:10.3,y:25.4,width:40.3,height:24.1)
        let copyOutput=try #require(retinaCanvas.export())
        let pinOutput=try #require(retinaCanvas.export(includeShell:false))
        #expect(pinOutput.width == 82 && pinOutput.height == 49)
        #expect(copyOutput.width > pinOutput.width && copyOutput.height > pinOutput.height)
        let pinFrame=retinaCanvas.pinFrame(for:pinOutput,on:CGRect(x:-1440,y:100,width:100,height:50))
        #expect(abs(pinFrame.minX - (-1430.0)) < 0.001)
        #expect(abs(pinFrame.minY - 125.0) < 0.001)
        #expect(abs(pinFrame.width - 41.0) < 0.001)
        #expect(abs(pinFrame.height - 24.5) < 0.001)

        let standardCanvas=ScreenshotCanvasView(image:image(),frame:CGRect(x:0,y:0,width:200,height:100),recording:false)
        standardCanvas.shell=true
        standardCanvas.selection=CGRect(x:20,y:10,width:90,height:40)
        let standardPin=try #require(standardCanvas.export(includeShell:false))
        #expect(standardPin.width == 90 && standardPin.height == 40)
        let standardFrame=standardCanvas.pinFrame(for:standardPin,on:CGRect(x:500,y:0,width:200,height:100))
        #expect(standardFrame == CGRect(x:520,y:10,width:90,height:40))
    }

    @Test("贴图滚轮忽略零增量、惯性阶段、横滑及过密事件，且支持还原 100%") func pinScrollFilteringAndReset() throws {
        _ = NSApplication.shared
        let initial=CGRect(x:100,y:100,width:200,height:100)
        let pin=PinController(image:image(),frame:initial)
        defer{pin.close()}
        let panel=try #require(pin.panel)
        let view=try #require(panel.contentView as? PinImageView)
        let baseline=panel.frame
        // 零增量（包括真实横向滚轮 NSEvent）与惯性/手势结束阶段均不改变尺寸
        view.handleScroll(deltaY:0,timestamp:1.0)
        #expect(panel.frame == baseline)
        if let cgEvent=CGEvent(scrollWheelEvent2Source:nil,units:.pixel,wheelCount:2,wheel1:0,wheel2:12,wheel3:0),let nsEvent=NSEvent(cgEvent:cgEvent) {
            view.scrollWheel(with:nsEvent)
            #expect(panel.frame == baseline)
        }
        view.handleScroll(deltaY:-10,momentumPhase:.changed,timestamp:1.1)
        #expect(panel.frame == baseline)
        view.handleScroll(deltaY:-10,phase:.ended,timestamp:1.2)
        #expect(panel.frame == baseline)
        view.handleScroll(deltaY:-10,phase:.cancelled,timestamp:1.3)
        #expect(panel.frame == baseline)
        view.handleScroll(deltaY:-10,phase:.mayBegin,timestamp:1.4)
        #expect(panel.frame == baseline)
        view.handleScroll(deltaX:16,deltaY:-2,hasPreciseDeltas:true,timestamp:1.5)
        #expect(panel.frame == baseline)
        // 正常滚动放大并受 30ms 节流约束（AppKit 窗口原点按整点对齐，奇数高度增量中心最多偏差 0.5pt）
        view.handleScroll(deltaY:1,timestamp:2.0)
        let zoomed=panel.frame
        #expect(abs(zoomed.width - 210) < 0.01 && abs(zoomed.height - 105) < 0.01)
        #expect(abs(zoomed.midX - baseline.midX) <= 0.5 && abs(zoomed.midY - baseline.midY) <= 0.5)
        view.handleScroll(deltaY:1,timestamp:2.01)
        #expect(panel.frame == zoomed)
        // 反向滚回精确还原 100%，右键/快捷键还原亦保持居中原尺寸
        view.handleScroll(deltaY:-1,timestamp:2.05)
        #expect(abs(panel.frame.width - baseline.width) < 0.01 && abs(panel.frame.height - baseline.height) < 0.01)
        view.handleScroll(deltaY:1,timestamp:2.10)
        #expect(panel.frame.width > baseline.width)
        view.resetScale()
        #expect(abs(panel.frame.width - baseline.width) < 0.01 && abs(panel.frame.height - baseline.height) < 0.01)
    }

    @Test("宽于 2000pt 的贴图缩放不被截断，最短边不小于 40pt 且保持纵横比") func pinScrollBoundsAndAspectRatio() throws {
        _ = NSApplication.shared
        let wide=CGRect(x:0,y:0,width:2400,height:1200)
        let wideZoomIn=PinController.scaledFrame(from:wide,originalSize:wide.size,factor:1.05)
        #expect(abs(wideZoomIn.width - 2520) < 0.01 && abs(wideZoomIn.height - 1260) < 0.01)
        let wideZoomOut=PinController.scaledFrame(from:wide,originalSize:wide.size,factor:1/1.05)
        #expect(wideZoomOut.width > 2280 && abs(wideZoomOut.width/wideZoomOut.height - 2) < 0.001)

        let pin=PinController(image:image(),frame:CGRect(x:0,y:0,width:2200,height:1100))
        defer{pin.close()}
        let panel=try #require(pin.panel)
        let view=try #require(panel.contentView as? PinImageView)
        view.handleScroll(deltaY:1,timestamp:3.0)
        #expect(panel.frame.width > 2200 && abs(panel.frame.width - 2310) < 1)

        let landscapeMin=PinController.scaledFrame(from:CGRect(x:0,y:0,width:200,height:100),originalSize:CGSize(width:200,height:100),factor:0.01)
        #expect(abs(landscapeMin.width - 80) < 0.01 && abs(landscapeMin.height - 40) < 0.01)

        let portraitMin=PinController.scaledFrame(from:CGRect(x:0,y:0,width:100,height:200),originalSize:CGSize(width:100,height:200),factor:0.01)
        #expect(abs(portraitMin.width - 40) < 0.01 && abs(portraitMin.height - 80) < 0.01)

        let tinyShrink=PinController.scaledFrame(from:CGRect(x:0,y:0,width:30,height:20),originalSize:CGSize(width:30,height:20),factor:0.95)
        #expect(abs(tinyShrink.width - 30) < 0.01 && abs(tinyShrink.height - 20) < 0.01)

        let maxZoom=PinController.scaledFrame(from:CGRect(x:0,y:0,width:200,height:100),originalSize:CGSize(width:200,height:100),factor:10)
        #expect(abs(maxZoom.width - 800) < 0.01 && abs(maxZoom.height - 400) < 0.01)
    }

    @Test("步骤编号排版按字形光学边界居中且多位数自适应缩放不贴边") func stepBadgeLayoutCenteringAndSizing() throws {
        let center=CGPoint(x:120,y:80)
        let samples=["1","7","8","9","10","15","25","88","100","888","1000"]
        var layouts:[String:StepBadgeLayout]=[:]
        for label in samples {
            let layout=try #require(StepBadgeLayout.make(text:label,center:center))
            layouts[label]=layout
            #expect(abs(layout.visualRect.midX - center.x) < 0.001)
            #expect(abs(layout.visualRect.midY - center.y) < 0.001)
            let cornerRadius=hypot(layout.visualRect.width/2,layout.visualRect.height/2)
            #expect(cornerRadius <= StepBadgeLayout.maxCornerRadius + 0.25)
            #expect(layout.visualRect.width <= StepBadgeLayout.maxContentWidth + 0.25)
            #expect(layout.visualRect.minX > center.x - StepBadgeLayout.radius + 2.5)
            #expect(layout.visualRect.maxX < center.x + StepBadgeLayout.radius - 2.5)
            #expect(layout.visualRect.minY > center.y - StepBadgeLayout.radius + 2.5)
            #expect(layout.visualRect.maxY < center.y + StepBadgeLayout.radius - 2.5)
        }
        #expect(layouts["1"]!.fontSize > layouts["25"]!.fontSize)
        #expect(layouts["25"]!.fontSize > layouts["100"]!.fontSize)
        #expect(layouts["100"]!.fontSize >= layouts["1000"]!.fontSize)
        #expect(layouts["1000"]!.fontSize >= StepBadgeLayout.minimumFontSize)
    }

    private func solidImage(width:Int,height:Int,color:NSColor)->CGImage {
        let ctx=CGContext(data:nil,width:width,height:height,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(color.cgColor);ctx.fill(CGRect(x:0,y:0,width:width,height:height))
        return ctx.makeImage()!
    }

    private func whiteInkStats(in raster:CaptureRaster,centerX:CGFloat,centerY:CGFloat,radius:CGFloat)->(box:CGRect,maxDistance:CGFloat,topCount:Int,bottomCount:Int)? {
        let minCol=max(0,Int(floor(centerX-radius)))
        let maxCol=min(raster.width-1,Int(ceil(centerX+radius)))
        let minRow=max(0,Int(floor(centerY-radius)))
        let maxRow=min(raster.height-1,Int(ceil(centerY+radius)))
        var minX=Int.max,maxX=Int.min,minY=Int.max,maxY=Int.min
        var maxDistance:CGFloat=0,topCount=0,bottomCount=0
        for row in minRow...maxRow {
            for col in minCol...maxCol {
                let idx=(row*raster.width+col)*4
                let r=raster.rgba[idx],g=raster.rgba[idx+1],b=raster.rgba[idx+2]
                // 默认步骤圆点为红色，数字为白色；取高亮度且低色差像素作为数字墨迹
                if r >= 180 && g >= 165 && b >= 165 {
                    minX=min(minX,col);maxX=max(maxX,col)
                    minY=min(minY,row);maxY=max(maxY,row)
                    let dx=(CGFloat(col)+0.5)-centerX,dy=(CGFloat(row)+0.5)-centerY
                    maxDistance=max(maxDistance,hypot(dx,dy))
                    if CGFloat(row)+0.5 < centerY {topCount += 1} else {bottomCount += 1}
                }
            }
        }
        guard minX <= maxX,minY <= maxY else {return nil}
        let box=CGRect(x:CGFloat(minX),y:CGFloat(minY),width:CGFloat(maxX-minX+1),height:CGFloat(maxY-minY+1))
        return (box,maxDistance,topCount,bottomCount)
    }

    @Test("步骤编号在导出与画布实时绘制中像素居中一致且无翻转偏移") func stepBadgeExportAndCanvasPixelCentering() throws {
        _ = NSApplication.shared
        let canvasSize=CGSize(width:480,height:600)
        let scale:CGFloat=2
        let bg=solidImage(width:Int(canvasSize.width*scale),height:Int(canvasSize.height*scale),color:NSColor(calibratedWhite:0.18,alpha:1))
        let canvas=ScreenshotCanvasView(image:bg,frame:CGRect(origin:.zero,size:canvasSize),recording:false)
        let window=NSWindow(contentRect:canvas.bounds,styleMask:.borderless,backing:.buffered,defer:false)
        window.isReleasedWhenClosed=false;window.contentView=canvas
        defer {canvas.releaseResources();window.contentView=nil;window.close()}

        let selection=CGRect(x:20,y:100,width:440,height:420)
        canvas.selection=selection;canvas.tool = .step

        var centers:[Int:CGPoint]=[:]
        for index in 1...100 {
            let col=(index-1)%10,row=(index-1)/10
            let center=CGPoint(x:60+CGFloat(col)*40,y:140+CGFloat(row)*38)
            centers[index]=center
            canvas.mouseDown(with:event(.leftMouseDown,center))
            canvas.mouseUp(with:event(.leftMouseUp,center))
        }
        #expect(canvas.history.items.count == 100)

        let checkedSteps=[1,7,8,9,10,15,25,99,100]

        // 1) 2x Retina 导出上下文像素居中校验
        let exported=try #require(canvas.export(includeShell:false))
        let exportRaster=try #require(LongCaptureController.raster(exported))
        for step in checkedSteps {
            let pt=try #require(centers[step])
            let cx=(pt.x-selection.minX)*scale
            let cy=(selection.maxY-pt.y)*scale
            let stats=try #require(whiteInkStats(in:exportRaster,centerX:cx,centerY:cy,radius:StepBadgeLayout.radius*scale))
            #expect(abs(stats.box.midX - cx) <= 1.0, "导出步骤 \(step) 水平偏差过大: \(stats.box.midX - cx)px")
            #expect(abs(stats.box.midY - cy) <= 1.0, "导出步骤 \(step) 垂直偏差过大: \(stats.box.midY - cy)px")
            #expect(stats.maxDistance <= (StepBadgeLayout.radius - 2.0)*scale, "导出步骤 \(step) 过于贴近圆边")
            if step == 7 {
                // 数字 7 上横笔画使上半部像素显著多于下半部，防止上下翻转
                #expect(stats.topCount > stats.bottomCount)
            }
        }

        // 2) 画布实时绘制上下文像素居中校验
        canvas.layoutSubtreeIfNeeded()
        let bitmap=try #require(canvas.bitmapImageRepForCachingDisplay(in:canvas.bounds))
        canvas.cacheDisplay(in:canvas.bounds,to:bitmap)
        let canvasImage=try #require(bitmap.cgImage)
        let canvasScale=CGFloat(canvasImage.width)/canvas.bounds.width
        let canvasRaster=try #require(LongCaptureController.raster(canvasImage))
        for step in checkedSteps {
            let pt=try #require(centers[step])
            let cx=pt.x*canvasScale
            let cy=(canvas.bounds.height-pt.y)*canvasScale
            let stats=try #require(whiteInkStats(in:canvasRaster,centerX:cx,centerY:cy,radius:StepBadgeLayout.radius*canvasScale))
            #expect(abs(stats.box.midX - cx) <= 1.0, "画布步骤 \(step) 水平偏差过大: \(stats.box.midX - cx)px")
            #expect(abs(stats.box.midY - cy) <= 1.0, "画布步骤 \(step) 垂直偏差过大: \(stats.box.midY - cy)px")
            #expect(stats.maxDistance <= (StepBadgeLayout.radius - 2.0)*canvasScale, "画布步骤 \(step) 过于贴近圆边")
            if step == 7 {
                #expect(stats.topCount > stats.bottomCount)
            }
        }

        // 3) 1x 非 Retina 导出像素居中校验
        let standardBg=solidImage(width:260,height:200,color:NSColor(calibratedWhite:0.18,alpha:1))
        let standardCanvas=ScreenshotCanvasView(image:standardBg,frame:CGRect(x:0,y:0,width:260,height:200),recording:false)
        standardCanvas.selection=standardCanvas.bounds;standardCanvas.tool = .step
        var standardCenters:[Int:CGPoint]=[:]
        for index in 1...25 {
            let col=(index-1)%5,row=(index-1)/5
            let pt=CGPoint(x:34+CGFloat(col)*48,y:28+CGFloat(row)*36)
            standardCenters[index]=pt
            standardCanvas.mouseDown(with:event(.leftMouseDown,pt))
            standardCanvas.mouseUp(with:event(.leftMouseUp,pt))
        }
        #expect(standardCanvas.history.items.count == 25)
        let standardExport=try #require(standardCanvas.export(includeShell:false))
        let standardRaster=try #require(LongCaptureController.raster(standardExport))
        for step in [1,9,10,25] {
            let pt=try #require(standardCenters[step])
            let cx=pt.x,cy=standardCanvas.bounds.height-pt.y
            let stats=try #require(whiteInkStats(in:standardRaster,centerX:cx,centerY:cy,radius:StepBadgeLayout.radius))
            #expect(abs(stats.box.midX - cx) <= 1.0, "1x 导出步骤 \(step) 水平偏差过大: \(stats.box.midX - cx)px")
            #expect(abs(stats.box.midY - cy) <= 1.0, "1x 导出步骤 \(step) 垂直偏差过大: \(stats.box.midY - cy)px")
        }
    }

}
