import AppKit

@MainActor struct CaptureAnnotationHistory {
    private(set) var items:[CaptureAnnotation]=[]
    private var past:[[CaptureAnnotation]]=[]
    private var future:[[CaptureAnnotation]]=[]
    var canUndo:Bool {!past.isEmpty}
    var canRedo:Bool {!future.isEmpty}
    mutating func append(_ item:CaptureAnnotation){commit(items+[item])}
    mutating func commit(_ items:[CaptureAnnotation]){past.append(self.items);self.items=items;future.removeAll()}
    mutating func undo(){guard let previous=past.popLast() else{return};future.append(items);items=previous}
    mutating func redo(){guard let next=future.popLast() else{return};past.append(items);items=next}
    mutating func clear(){items.removeAll();past.removeAll();future.removeAll()}
    mutating func remove(at index:Int){guard items.indices.contains(index) else{return};var next=items;next.remove(at:index);commit(next)}
    func stepNumber(at index:Int)->Int {items.prefix(index+1).filter{$0.tool == .step}.count}
}
@MainActor extension CaptureAnnotation {
    var bounds:CGRect {
        guard let first=points.first else{return .zero}
        if tool == .text {let size=text.size(withAttributes:[.font:NSFont.systemFont(ofSize:16+width*2)]);return CGRect(origin:first,size:size)}
        if tool == .step {return CGRect(x:first.x-13,y:first.y-13,width:26,height:26)}
        let xs=points.map(\.x),ys=points.map(\.y)
        return CGRect(x:xs.min() ?? 0,y:ys.min() ?? 0,width:(xs.max() ?? 0)-(xs.min() ?? 0),height:(ys.max() ?? 0)-(ys.min() ?? 0))
    }
    func hit(_ p:CGPoint)->Bool {
        let tolerance=width+5
        if [.line,.wave,.arrow,.pen].contains(tool) {
            for (a,b) in zip(points,points.dropFirst()) {
                let dx=b.x-a.x,dy=b.y-a.y,length=dx*dx+dy*dy
                let t=length>0 ? max(0,min(1,((p.x-a.x)*dx+(p.y-a.y)*dy)/length)):0
                if hypot(p.x-a.x-t*dx,p.y-a.y-t*dy)<=tolerance+(tool == .wave ? 5:0) {return true}
            };return false
        }
        if tool == .rectangle {return bounds.insetBy(dx:-tolerance,dy:-tolerance).contains(p) && !bounds.insetBy(dx:tolerance,dy:tolerance).contains(p)}
        return bounds.insetBy(dx:-3,dy:-3).contains(p)
    }
    func translated(_ delta:CGPoint)->CaptureAnnotation {var copy=self;copy.points=points.map{CGPoint(x:$0.x+delta.x,y:$0.y+delta.y)};return copy}
    static func snapped(_ point:CGPoint,from origin:CGPoint)->CGPoint {let dx=point.x-origin.x,dy=point.y-origin.y,length=hypot(dx,dy);let angle=(atan2(dy,dx)/(.pi/4)).rounded()*(.pi/4);return CGPoint(x:origin.x+cos(angle)*length,y:origin.y+sin(angle)*length)}
}
