import ScreenCaptureKit

@MainActor enum CaptureResolution {
    static func configuration(pointSize:CGSize,pixelScale:CGFloat)->SCStreamConfiguration {
        let configuration=SCStreamConfiguration()
        configuration.width=max(1,Int((pointSize.width*pixelScale).rounded()))
        configuration.height=max(1,Int((pointSize.height*pixelScale).rounded()))
        return configuration
    }
}
