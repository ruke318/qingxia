import Foundation

/// 最终图像的唯一连续像素所有者。系统图像提供器持有本对象，结束预览后直接释放。
public final class CapturePixelBuffer: @unchecked Sendable {
    public let width:Int
    public let height:Int
    public let byteCount:Int
    public let bytes:UnsafeMutableRawPointer
    public init(width:Int,height:Int) {
        self.width=width;self.height=height;self.byteCount=width*height*4
        bytes = .allocate(byteCount:byteCount,alignment:64)
    }
    deinit {bytes.deallocate()}
}
