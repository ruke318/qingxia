import AppKit

// 原版搜索栏没有输入控件边框，文字在整行高度内居中。
@MainActor final class LauncherTextField:NSTextField {
    override init(frame:NSRect){
        super.init(frame:frame)
        cell=LauncherTextFieldCell(textCell:"")
        isBezeled=false;isBordered=false;drawsBackground=false;focusRingType = .none
        usesSingleLineMode=true
    }
    required init?(coder:NSCoder){fatalError("不支持从归档加载")}
}

@MainActor final class LauncherTextFieldCell:NSTextFieldCell {
    override func drawingRect(forBounds bounds:NSRect)->NSRect{
        var rect=super.drawingRect(forBounds:bounds)
        let height=min(rect.height,cellSize(forBounds:bounds).height)
        rect.origin.y += (rect.height-height)/2
        rect.size.height=height
        return rect
    }
    override func edit(withFrame rect:NSRect,in controlView:NSView,editor:NSText,delegate:Any?,event:NSEvent?){
        super.edit(withFrame:drawingRect(forBounds:rect),in:controlView,editor:editor,delegate:delegate,event:event)
    }
    override func select(withFrame rect:NSRect,in controlView:NSView,editor:NSText,delegate:Any?,start:Int,length:Int){
        super.select(withFrame:drawingRect(forBounds:rect),in:controlView,editor:editor,delegate:delegate,start:start,length:length)
    }
}
