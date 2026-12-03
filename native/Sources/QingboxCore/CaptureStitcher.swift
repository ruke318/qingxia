import Foundation

/// 亮度取样、移动列、固定头尾、双向位置追踪，拒绝无法唯一确认的重叠。
public final class CaptureStitcher: @unchecked Sendable {
    public static let pixelByteLimit=128*1024*1024
    public private(set) var pixelBytesAllocated=0
    public private(set) var limitReason:String?
    private struct PixelBlock {let bytes:[UInt8];var range:Range<Int>}
    private var blocks:[PixelBlock]=[]
    private var header:[UInt8]=[],footer:[UInt8]=[]
    private var bodyHeight=0
    private let width:Int
    public var height:Int {top+bodyHeight+bottom}
    public var retainedPixelBytes:Int {blocks.reduce(0){$0+$1.bytes.count}+header.count+footer.count+(previous?.rgba.count ?? 0)}
    /// 仅在完成预览或导出时合成，不得用于捕获循环的进度显示。
    public var image:CaptureRaster {compose()}
    public func thumbnail(maxWidth: Int, maxHeight: Int) -> CaptureRaster {
        let scale = min(1, Double(maxWidth) / Double(width), Double(maxHeight) / Double(height))
        let previewWidth = max(1, Int(Double(width) * scale))
        let previewHeight = max(1, Int(Double(height) * scale))
        let rowBytes = width * 4
        let columns = (0..<previewWidth).map { $0 * (width - 1) / max(1, previewWidth - 1) * 4 }
        var preview = [UInt8](repeating: 0, count: previewWidth * previewHeight * 4)
        var targetRow = 0
        var firstRow = 0

        // 直接从已拼接的行块取样，避免在滚动时合成全尺寸长图。
        preview.withUnsafeMutableBytes { destination in
            func sample(_ bytes: [UInt8], _ range: Range<Int>) {
                let endRow = firstRow + range.count / rowBytes
                bytes.withUnsafeBytes { source in
                    while targetRow < previewHeight {
                        let sourceRow = targetRow * (height - 1) / max(1, previewHeight - 1)
                        guard sourceRow < endRow else { break }
                        let rowOffset = range.lowerBound + (sourceRow - firstRow) * rowBytes
                        let target = destination.baseAddress!.advanced(by: targetRow * previewWidth * 4)
                        for (column, offset) in columns.enumerated() {
                            target.advanced(by: column * 4).copyMemory(from: source.baseAddress!.advanced(by: rowOffset + offset), byteCount: 4)
                        }
                        targetRow += 1
                    }
                }
                firstRow = endRow
            }
            sample(header, header.indices)
            for block in blocks { sample(block.bytes, block.range) }
            sample(footer, footer.indices)
        }
        return CaptureRaster(width: previewWidth, height: previewHeight, rgba: preview)
    }
    private func compose()->CaptureRaster {
        precondition(height>0)
        var bytes=[UInt8]();bytes.reserveCapacity(width*height*4)
        bytes.append(contentsOf:header)
        for block in blocks {bytes.append(contentsOf:block.bytes[block.range])}
        bytes.append(contentsOf:footer)
        return CaptureRaster(width:width,height:height,rgba:bytes)
    }
    /// 一次合成后立即释放行块及前帧；调用方独占持有最终连续像素。
    public func consumeImage()->CaptureRaster {
        let result=compose();blocks.removeAll();header.removeAll();footer.removeAll();previous=nil
        return result
    }
    /// 预览直接接管本缓冲；逐块复制后释放旧块，避免多份整图同时存活。
    public func consumePixelBuffer()->CapturePixelBuffer {
        let output=CapturePixelBuffer(width:width,height:height)
        var offset=0
        func copy(_ bytes:[UInt8],_ range:Range<Int>) {
            guard !range.isEmpty else{return}
            bytes.withUnsafeBytes {source in
                output.bytes.advanced(by:offset).copyMemory(from:source.baseAddress!.advanced(by:range.lowerBound),byteCount:range.count)
            }
            offset += range.count
        }
        copy(header,header.indices);header.removeAll()
        while !blocks.isEmpty {
            let block=blocks.removeFirst();copy(block.bytes,block.range)
        }
        copy(footer,footer.indices);footer.removeAll();previous=nil
        return output
    }
    public private(set) var limited=false
    private var previous:CaptureRaster?
    private var top=0, bottom=0, position=0
    private var fixed=false
    /// 必须由同一个串行工作 actor 独占使用；禁止跨任务并发读写。
    public init(first:CaptureRaster) {
        width=first.width
        let rowBytes=first.width*4
        let allowed=min(20000,max(1,Self.pixelByteLimit/4/rowBytes))
        let rows=min(first.height,allowed)
        let body=Array(first.rgba[..<(rows*rowBytes)])
        blocks=[PixelBlock(bytes:body,range:body.indices)];bodyHeight=rows;pixelBytesAllocated=body.count
        previous=rows==first.height ? first:CaptureRaster(width:first.width,height:rows,rgba:body)
        limited=rows<first.height || rows==20000
        if limited {limitReason=rows==20000 ? "已到 20000 像素上限":"已到 128 MB 像素缓冲上限"}
    }
    public func append(_ frame:CaptureRaster, ignoringRight scrollbarPixels: Int = 0)->Bool {
        guard let previous,frame.width==previous.width,frame.height==previous.height,!limited else{return false}
        let w=frame.width,h=frame.height, stride=w*4
        let usableWidth = w - min(max(16, scrollbarPixels), w / 2)
        let xs=Array(Swift.stride(from:0,to:usableWidth,by:max(1,w/128)))
        func gray(_ f:CaptureRaster,_ x:Int,_ y:Int)->Int {let i=y*stride+x*4;return (Int(f.rgba[i])*77+Int(f.rgba[i+1])*150+Int(f.rgba[i+2])*29)>>8}
        let a=previous
        let moving=xs.filter { x in (0..<h).filter {abs(gray(a,x,$0)-gray(frame,x,$0))>40}.count>max(1,h/100) }
        guard !moving.isEmpty else {return false}
        func unchanged(_ y:Int)->Bool {moving.allSatisfy {abs(gray(a,$0,y)-gray(frame,$0,y))<=8}}
        func strong(_ rows:Range<Int>)->Bool {rows.contains { y in let row=xs.map {gray(a,$0,y)};let mean=row.reduce(0,+)/row.count;return row.filter{abs($0-mean)>64}.count>=2}}
        var t=top,b=bottom
        if !fixed {
            t=0;while t<h/3 && unchanged(t) {t+=1}; if !strong(0..<t) {t=0}
            b=0;while b<h/3 && unchanged(h-b-1) {b+=1}; if !strong((h-b)..<h) {b=0}
        }
        let length=h-t-b, maximum=length-max(12,length/8)
        guard maximum>0 else {return false}
        let pa=CaptureStitchBand(data:(t..<(h-b)).flatMap {y in moving.map {gray(a,$0,y)}},width:moving.count)
        let pb=CaptureStitchBand(data:(t..<(h-b)).flatMap {y in moving.map {gray(frame,$0,y)}},width:moving.count)
        let still=pa.mismatch(pb,offset:0)
        let mask=pa.data.indices.map {i in abs(pa.data[i]-pb.data[i])<=8 && abs(pa.data[i]-pa.means[i/pa.width])>24}
        let step=max(1,(length+359)/360),groups=max(1,(moving.count+63)/64)
        let smallA=pa.shrink(rows:step,columns:groups),smallB=pb.shrink(rows:step,columns:groups)
        let limit=min(maximum/step,smallA.height-1)
        let costs=(-limit...limit).map {($0,smallA.mismatch(smallB,offset:$0,diff:20,ink:12,minimumInk:6))}
        var minima=costs.indices.filter {i in (i==0 || costs[i-1].1>=costs[i].1) && (i==costs.count-1 || costs[i+1].1>=costs[i].1)}.map {costs[$0]}.filter {$0.1.isFinite}
        minima.sort {$0.1<$1.1}
        var found:[(Int,Double)]=[]
        for (coarse,_) in minima.prefix(6) {
            var local:(Int,Double)?
            for d in max(-maximum,coarse*step-step)...min(maximum,coarse*step+step) where d != 0 {
                let cost=pa.mismatch(pb,offset:d,fixed:mask)
                if cost.isFinite && (local==nil || cost<local!.1-0.000001 || (abs(cost-local!.1)<0.000001 && abs(d)<abs(local!.0))) {local=(d,cost)}
            }
            if let local {found.append(local)}
        }
        // 稀疏高频内容缩图后可能缺少可靠局部极小值，用原像素距离的稀疏取样补候选。
        let sparse=(-maximum...maximum).filter {$0 != 0}.map {($0,pa.sparseMismatch(pb,offset:$0))}.sorted {$0.1<$1.1}
        for (offset,_) in sparse.prefix(4) {found.append((offset,pa.mismatch(pb,offset:offset,fixed:mask)))}
        found.sort {abs($0.1-$1.1)<0.000001 ? abs($0.0)<abs($1.0):$0.1<$1.1}
        guard let best=found.first,best.1<=0.3,best.1<=still*0.5 else{return false}
        if let rival=found.first(where:{abs($0.0-best.0)>2*step}),rival.1<best.1*1.5 || rival.1<best.1+0.05 {return false}
        if !fixed {
            top=t;bottom=b;fixed=true
            header=Array(a.rgba[..<(top*stride)])
            footer=Array(frame.rgba[((h-bottom)*stride)...])
            pixelBytesAllocated += header.count+footer.count
            blocks[0].range=(top*stride)..<((h-bottom)*stride)
            bodyHeight -= top+bottom
        }
        let next=position+best.0
        let needed=next<0 ? -next:max(0,next+length-bodyHeight)
        // 回到已覆盖的范围时不接触行块，不分配或复制整图。
        if needed==0 {
            position=next;self.previous=frame;updateFooter(frame)
            return true
        }
        // 给新旧两帧及可能更新的底栏预留空间，持久像素缓冲加输入帧不超过 128 MiB。
        let byteCapacity=max(0,(Self.pixelByteLimit-retainedPixelBytes-frame.rgba.count-footer.count)/stride)
        let heightCapacity=max(0,20000-height)
        let added=min(needed,min(byteCapacity,heightCapacity))
        if added>0 {
            let firstRow=next<0 ? top:top+length-needed
            let bytes=Array(frame.rgba[(firstRow*stride)..<((firstRow+added)*stride)])
            let block=PixelBlock(bytes:bytes,range:bytes.indices)
            if next<0 {
                blocks.insert(block,at:0)
            } else {
                blocks.append(block)
            }
            bodyHeight += added;pixelBytesAllocated += bytes.count
        }
        position=max(0,next);self.previous=frame;updateFooter(frame)
        limited=added<needed || height==20000
        if limited {limitReason=heightCapacity<=byteCapacity ? "已到 20000 像素上限":"已到 128 MB 像素缓冲上限"}
        return true
    }
    private func updateFooter(_ frame:CaptureRaster) {
        guard bottom>0 else{return}
        let slice=frame.rgba[((frame.height-bottom)*width*4)...]
        if !footer.elementsEqual(slice) {footer=Array(slice);pixelBytesAllocated += footer.count}
    }

}

/// 与旧版一致：按内容量归一化错位比例，粗图取均值而非跳行，避免漏掉非整步距离。
private struct CaptureStitchBand {
    let data:[Int],width:Int,height:Int,means:[Int],content:[Int]
    init(data:[Int],width:Int) {
        self.data=data;self.width=width;self.height=data.count/width
        var means=[Int](),content=[Int]();content.append(0)
        for y in 0..<(data.count/width) {
            let row=data[(y*width)..<((y+1)*width)],mean=row.reduce(0,+)/width
            means.append(mean);content.append(content.last!+row.filter{abs($0-mean)>24}.count)
        }
        self.means=means;self.content=content
    }
    func mismatch(_ other:Self,offset:Int,diff:Int=40,ink:Int=24,minimumInk:Int=24,fixed:[Bool]?=nil)->Double {
        if Task<Never,Never>.isCancelled {return .infinity}
        let count=height-abs(offset),a=max(0,offset),b=max(0,-offset)
        guard count>0 else{return .infinity}
        var amount=0
        if ink==24 {amount=(content[a+count]-content[a]+other.content[b+count]-other.content[b])/2}
        else {
            for y in 0..<count {for x in 0..<width {
                if abs(data[(a+y)*width+x]-means[a+y])>ink {amount+=1}
                if abs(other.data[(b+y)*width+x]-other.means[b+y])>ink {amount+=1}
            }};amount/=2
        }
        guard amount>=minimumInk else{return .infinity}
        var wrong=0
        for y in 0..<count {for x in 0..<width {
            let ai=(a+y)*width+x,bi=(b+y)*width+x
            if let fixed, fixed[ai] || fixed[bi] {continue}
            if abs(data[ai]-other.data[bi])>diff {wrong+=1}
        }}
        return Double(wrong)/Double(amount)
    }
    func sparseMismatch(_ other:Self,offset:Int)->Double {
        if Task<Never,Never>.isCancelled {return .infinity}
        let count=height-abs(offset),a=max(0,offset),b=max(0,-offset)
        var wrong=0,amount=0
        for y in Swift.stride(from:0,to:count,by:max(1,height/100)) {for x in Swift.stride(from:0,to:width,by:max(1,width/32)) {
            let av=data[(a+y)*width+x],bv=other.data[(b+y)*width+x]
            if abs(av-means[a+y])>24 || abs(bv-other.means[b+y])>24 {amount+=1}
            if abs(av-bv)>40 {wrong+=1}
        }}
        return amount>=6 ? Double(wrong)/Double(amount):.infinity
    }
    func shrink(rows:Int,columns:Int)->Self {
        let groups=(width+columns-1)/columns
        var result=[Int]();result.reserveCapacity(height/rows*groups)
        for y in 0..<(height/rows) {for group in 0..<groups {
            let start=group*columns,end=min(width,start+columns)
            var sum=0
            for row in y*rows..<(y+1)*rows {for x in start..<end {sum+=data[row*width+x]}}
            result.append(sum/((end-start)*rows))
        }}
        return Self(data:result,width:groups)
    }
}
