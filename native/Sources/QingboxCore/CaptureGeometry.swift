import Foundation
import CoreGraphics

public enum CaptureHandle: CaseIterable { case northWest,north,northEast,east,southEast,south,southWest,west }
public enum CaptureGeometry {
    public static func pixelRect(_ rect: CGRect, screen: CGRect, pixels: CGSize) -> CGRect {
        let r = rect.intersection(screen), sx = pixels.width/screen.width, sy = pixels.height/screen.height
        return CGRect(x: (r.minX-screen.minX)*sx,y: (screen.maxY-r.maxY)*sy,width: r.width*sx,height:r.height*sy).integral
    }
    public static func resize(_ rect: CGRect, handle: CaptureHandle, delta: CGPoint, bounds: CGRect) -> CGRect {
        var x0=rect.minX, x1=rect.maxX, y0=rect.minY, y1=rect.maxY
        if [.northWest,.west,.southWest].contains(handle) { x0 = min(x1-2,max(bounds.minX,x0+delta.x)) }
        if [.northEast,.east,.southEast].contains(handle) { x1 = max(x0+2,min(bounds.maxX,x1+delta.x)) }
        if [.southWest,.south,.southEast].contains(handle) { y0 = min(y1-2,max(bounds.minY,y0+delta.y)) }
        if [.northWest,.north,.northEast].contains(handle) { y1 = max(y0+2,min(bounds.maxY,y1+delta.y)) }
        return CGRect(x:x0,y:y0,width:x1-x0,height:y1-y0)
    }
}
public struct CaptureHistory<Value> {
    public private(set) var items: [Value] = []
    private var undone: [Value] = []
    public init() {}
    public mutating func append(_ item: Value) { items.append(item); undone.removeAll() }
    public mutating func undo() { if let item=items.popLast() { undone.append(item) } }
    public mutating func redo() { if let item=undone.popLast() { items.append(item) } }
    public mutating func clear() { items.removeAll(); undone.removeAll() }
}
public struct CaptureSessionState {
    public private(set) var active=false
    public private(set) var generation:UInt64=0
    public init() {}
    public mutating func begin() -> UInt64? { guard !active else {return nil}; generation &+= 1; active=true; return generation }
    public mutating func cancel() { active=false; generation &+= 1 }
    public func accepts(_ value:UInt64)->Bool { active && value==generation }
    public func acceptsSaveCompletion(_ saved:Bool,generation:UInt64)->Bool {saved && accepts(generation)}
}
public struct CaptureRaster: Sendable {
    public let width:Int, height:Int
    public let rgba:[UInt8]
    public init(width:Int,height:Int,rgba:[UInt8]) { precondition(width>0 && height>0 && rgba.count==width*height*4); self.width=width;self.height=height;self.rgba=rgba }
    public static func joinRows(_ frames:[CaptureRaster],ranges:[Range<Int>])->CaptureRaster {
        let width=frames[0].width
        return CaptureRaster(width:width,height:ranges.reduce(0){$0+$1.count},rgba:zip(frames,ranges).flatMap { f,r in Array(f.rgba[(r.lowerBound*width*4)..<(r.upperBound*width*4)]) })
    }
}
