import AppKit
import Testing
@testable import QingboxNative

@Suite(.serialized) @MainActor struct CaptureResolutionTests {
    @Test("两块实机Retina屏幕按渲染像素采集而不是逻辑点",arguments:[CGSize(width:2056,height:1329),CGSize(width:2560,height:1440)])
    func retinaScreen(_ points:CGSize) {
        let configuration=CaptureResolution.configuration(pointSize:points,pixelScale:2)
        #expect(configuration.width == Int(points.width)*2)
        #expect(configuration.height == Int(points.height)*2)
    }
    @Test("非Retina与局部截图保留实际像素边界")
    func regionSize() {
        let screenshot=CaptureResolution.configuration(pointSize:CGSize(width:641,height:359),pixelScale:1)
        #expect(screenshot.width == 641 && screenshot.height == 359)
        let region=CaptureResolution.configuration(pointSize:CGSize(width:641.5,height:359.5),pixelScale:2)
        #expect(region.width == 1283 && region.height == 719)
    }
}
