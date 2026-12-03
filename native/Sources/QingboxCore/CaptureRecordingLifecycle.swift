import Foundation

/// 文件写完与捕获流停止是两个独立事件，两个都确认以后才允许释放或退出。
public struct CaptureRecordingLifecycle {
    public private(set) var preparing=true
    public private(set) var outputStarted=false
    public private(set) var stopRequested=false
    public private(set) var streamEnded=false
    public private(set) var outputEnded=false
    private var stopping=false
    private var completed=false
    public init() {}
    public mutating func captureCompleted(){preparing=false}
    public mutating func recordingStarted(){outputStarted=true}
    public mutating func requestStop()->Bool {
        stopRequested=true
        guard !preparing,!streamEnded,!stopping,!completed else{return false}
        stopping=true;return true
    }
    public mutating func stopCompleted(success:Bool){stopping=false;if success {streamEnded=true}}
    public mutating func streamDidEnd(){streamEnded=true}
    public mutating func outputDidEnd(){outputEnded=true;stopRequested=true}
    public mutating func takeCompletion()->Bool {
        guard !preparing,!stopping,streamEnded,outputEnded,!completed else{return false};completed=true;return true
    }
}
