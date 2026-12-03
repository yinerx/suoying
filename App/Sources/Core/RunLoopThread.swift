import Foundation

/// 一条自带 RunLoop 的后台线程。AXObserver 的回调挂在它上面，
/// 这样 AX 通知和随后的 AX 读取都不会占用主线程。
final class RunLoopThread: Thread {
    private var runLoop: CFRunLoop?
    private let started = DispatchSemaphore(value: 0)

    init(name: String, qualityOfService: QualityOfService = .userInitiated) {
        super.init()
        self.name = name
        self.qualityOfService = qualityOfService
    }

    /// 启动并等到 RunLoop 就绪。
    func startAndWait() {
        start()
        started.wait()
    }

    override func main() {
        runLoop = CFRunLoopGetCurrent()
        // RunLoop 没有任何 source 时会立刻返回，挂一个空端口让它常驻。
        RunLoop.current.add(NSMachPort(), forMode: .default)
        started.signal()
        while !isCancelled {
            RunLoop.current.run(mode: .default, before: .distantFuture)
        }
    }

    func perform(_ block: @escaping () -> Void) {
        guard let runLoop else { return }
        CFRunLoopPerformBlock(runLoop, CFRunLoopMode.defaultMode.rawValue, block)
        CFRunLoopWakeUp(runLoop)
    }

    func addSource(_ source: CFRunLoopSource) {
        guard let runLoop else { return }
        CFRunLoopAddSource(runLoop, source, .defaultMode)
        CFRunLoopWakeUp(runLoop)
    }

    func removeSource(_ source: CFRunLoopSource) {
        guard let runLoop else { return }
        CFRunLoopRemoveSource(runLoop, source, .defaultMode)
        CFRunLoopWakeUp(runLoop)
    }
}
