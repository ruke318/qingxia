import Testing
import CoreGraphics
@testable import QingboxCore

@Suite("截图核心") struct CaptureTests {
    @Test("负坐标屏幕与双倍像素裁切") func coordinates() {
        let screen = CGRect(x: -1440, y: -200, width: 1440, height: 900)
        let rect = CGRect(x: -1340, y: -100, width: 300, height: 200)
        #expect(CaptureGeometry.pixelRect(rect, screen: screen, pixels: CGSize(width: 2880, height: 1800)) == CGRect(x: 200, y: 1200, width: 600, height: 400))
    }
    @Test("八方向缩放保留屏幕边界") func resize() {
        let result = CaptureGeometry.resize(CGRect(x: 30,y: 40,width: 100,height: 80), handle: .southWest, delta: CGPoint(x: -100,y: -100), bounds: CGRect(x: 0,y: 0,width: 300,height: 200))
        #expect(result == CGRect(x: 0,y: 0,width: 130,height: 120))
    }
    @Test("撤销后新增清除重做") func history() {
        var history = CaptureHistory<Int>(); history.append(1); history.append(2); history.undo()
        #expect(history.items == [1]); history.redo(); #expect(history.items == [1,2])
        history.undo(); history.append(3); history.redo(); #expect(history.items == [1,3])
    }
    @Test("取消令旧异步回调失效并释放状态") func generation() {
        var state = CaptureSessionState(); let generation = state.begin()!
        #expect(state.begin() == nil); state.cancel(); #expect(!state.accepts(generation)); #expect(!state.active)
        #expect(state.begin() != generation)
    }
    @Test("上下拼接不重复与限高") func stitching() {
        func frame(_ origin: Int) -> CaptureRaster {
            var data = [UInt8]()
            for y in 0..<80 { for x in 0..<48 { let v = UInt8(((y + origin) * 71 + x * 37 + (y + origin) * x * 13) % 251); data += [v,v,v,255] } }
            return CaptureRaster(width: 48,height: 80,rgba: data)
        }
        let stitch = CaptureStitcher(first: frame(40))
        #expect(stitch.thumbnail(maxWidth:48,maxHeight:120).rgba == frame(40).rgba)
        let down = stitch.append(frame(60)); #expect(down)
        #expect(stitch.thumbnail(maxWidth:48,maxHeight:120).height == 100)
        #expect(stitch.image.height == 100); let up = stitch.append(frame(20)); #expect(up); #expect(stitch.image.height == 120)
        #expect(stitch.image.rgba == CaptureRaster.joinRows([frame(20)], ranges: [0..<80]).rgba + Array(frame(60).rgba[(40*48*4)...]))
        let preview = stitch.thumbnail(maxWidth:48,maxHeight:60)
        #expect(preview.width == 24 && preview.height == 60)
        let full = stitch.image
        #expect(preview.rgba.prefix(4) == full.rgba.prefix(4))
        #expect(preview.rgba.suffix(4) == full.rgba.suffix(4))
    }
    @Test("固定头尾只出现一次，返回旧位置不追加") func fixedBars() {
        func frame(_ origin:Int)->CaptureRaster {
            var bytes=[UInt8]()
            for y in 0..<100 {for x in 0..<64 {
                let row=y<10 || y>=90 ? y:y+origin
                let v=UInt8((row*71+x*37+row*x*13)%251);bytes += [v,v,v,255]
            }}
            return CaptureRaster(width:64,height:100,rgba:bytes)
        }
        let stitch=CaptureStitcher(first:frame(0))
        let down=stitch.append(frame(20));#expect(down);#expect(stitch.image.height==120)
        let back=stitch.append(frame(0));#expect(back);#expect(stitch.image.height==120)
        let again=stitch.append(frame(20));#expect(again);#expect(stitch.image.height==120)
        let header=Array(stitch.image.rgba.prefix(10*64*4)),footer=Array(stitch.image.rgba.suffix(10*64*4))
        #expect(header==Array(frame(0).rgba.prefix(10*64*4)))
        #expect(footer==Array(frame(0).rgba.suffix(10*64*4)))
    }

    @Test("高分辨率奇数滚动距离也能匹配") func oddOffset() {
        func frame(_ origin:Int)->CaptureRaster {
            var bytes=[UInt8]()
            for y in 0..<480 {for x in 0..<80 {
                let row=y+origin
                let v:UInt8=(row%17<10 && x%13<7) ? UInt8((row*71+x*37+row*x*13)%200):255
                bytes += [v,v,v,255]
            }}
            return CaptureRaster(width:80,height:480,rgba:bytes)
        }
        let stitch=CaptureStitcher(first:frame(0));let moved=stitch.append(frame(37));#expect(moved);#expect(stitch.image.height==517)
    }

    @Test("录屏停止与输出回调任意顺序均等待两方且仅完成一次") func recordingCompletion() {
        for fileFirst in [true,false] {
            var state=CaptureRecordingLifecycle();state.captureCompleted();let stop=state.requestStop();#expect(stop)
            if fileFirst {state.outputDidEnd()}else{state.stopCompleted(success:true)}
            let early=state.takeCompletion();#expect(!early)
            if fileFirst {state.stopCompleted(success:true)}else{state.outputDidEnd()}
            let done=state.takeCompletion(),twice=state.takeCompletion();#expect(done);#expect(!twice)
        }
    }
    @Test("录屏准备阶段延后停止，停止失败可重试且不提前释放") func recordingStopRace() {
        var state=CaptureRecordingLifecycle();let early=state.requestStop();#expect(!early)
        state.captureCompleted();let stop=state.requestStop(),duplicate=state.requestStop();#expect(stop);#expect(!duplicate)
        state.outputDidEnd();state.stopCompleted(success:false)
        let done=state.takeCompletion(),retry=state.requestStop();#expect(!done);#expect(retry)
        state.stopCompleted(success:true);let final=state.takeCompletion();#expect(final)
    }

    @Test("任何输入都不得突破两万像素高度") func maximumHeight() {
        let frame=CaptureRaster(width:4,height:20001,rgba:[UInt8](repeating:255,count:4*20001*4))
        let stitch=CaptureStitcher(first:frame);#expect(stitch.limited);#expect(stitch.image.height==20000)
        let added=stitch.append(frame);#expect(!added);#expect(stitch.image.height==20000)
    }

    @Test("录屏终结通知早于启动返回时必须继续等待") func recordingWaitsForStartReturn() {
        var state=CaptureRecordingLifecycle();state.streamDidEnd();state.outputDidEnd()
        let early=state.takeCompletion();#expect(!early)
        state.captureCompleted();let done=state.takeCompletion();#expect(done)
    }
    @Test("录屏终结通知早于停止返回时必须继续等待") func recordingWaitsForStopReturn() {
        var state=CaptureRecordingLifecycle();state.captureCompleted();_ = state.requestStop()
        state.streamDidEnd();state.outputDidEnd();let early=state.takeCompletion();#expect(!early)
        state.stopCompleted(success:true);let done=state.takeCompletion();#expect(done)
    }
    @Test("旧保存完成不能终止新捕获会话，取消保存不结束会话") func saveGeneration() {
        var state=CaptureSessionState();let old=state.begin()!;state.cancel();let current=state.begin()!
        #expect(!state.acceptsSaveCompletion(true,generation:old))
        #expect(!state.acceptsSaveCompletion(false,generation:current))
        #expect(state.acceptsSaveCompletion(true,generation:current));#expect(state.active)
    }
    @Test("长图回滚已覆盖区域不分配像素缓冲，有新增只分配新行") func stitchAllocations() {
        func frame(_ origin:Int)->CaptureRaster {
            var bytes=[UInt8]();bytes.reserveCapacity(48*80*4)
            for y in 0..<80 {for x in 0..<48 {let row=y+origin,v=UInt8((row*71+x*37+row*x*13)%251);bytes += [v,v,v,255]}}
            return CaptureRaster(width:48,height:80,rgba:bytes)
        }
        let stitch=CaptureStitcher(first:frame(0)),initial=stitch.pixelBytesAllocated
        _ = stitch.append(frame(20));#expect(stitch.pixelBytesAllocated-initial==20*48*4)
        let before=stitch.pixelBytesAllocated
        _ = stitch.append(frame(0));_ = stitch.append(frame(20))
        #expect(stitch.pixelBytesAllocated==before);#expect(stitch.height==100)
        #expect(stitch.retainedPixelBytes<=CaptureStitcher.pixelByteLimit)
    }

    @Test("长图连续像素所有权交接后旧行块立即清空") func stitchBufferOwnership() {
        let first=CaptureRaster(width:8,height:10,rgba:Array(repeating:201,count:8*10*4))
        let stitch=CaptureStitcher(first:first),pixels=stitch.consumePixelBuffer()
        #expect(stitch.retainedPixelBytes==0);#expect(pixels.byteCount==320)
        let actual=Array(UnsafeBufferPointer(start:pixels.bytes.assumingMemoryBound(to:UInt8.self),count:pixels.byteCount))
        #expect(actual==first.rgba)
    }

}
