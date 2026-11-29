import Foundation
import Network

nonisolated final class PendingMobileLogoutConnectivityMonitor: @unchecked Sendable {
    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "com.wokant.LuminoStudy.pending-mobile-logout-connectivity")
    private let lock = NSLock()
    private let onConnectivityAvailable: @Sendable () -> Void
    private var lastPathAvailable: Bool?

    init(onConnectivityAvailable: @escaping @Sendable () -> Void) {
        self.onConnectivityAvailable = onConnectivityAvailable
    }

    func start() {
        monitor.pathUpdateHandler = { [weak self] path in
            self?.pathDidChange(isAvailable: path.status == .satisfied)
        }
        monitor.start(queue: queue)
    }

    deinit {
        monitor.cancel()
    }

    private func pathDidChange(isAvailable: Bool) {
        lock.lock()
        let shouldNotify = isAvailable && lastPathAvailable != true
        lastPathAvailable = isAvailable
        lock.unlock()

        if shouldNotify {
            onConnectivityAvailable()
        }
    }
}
