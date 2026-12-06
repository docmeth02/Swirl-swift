#if canImport(Darwin)
import Foundation

/// Advertises the server as `_wired._tcp` on the local network, the way the
/// original wired server did, so classic clients can find it.
final class BonjourAdvertiser: NSObject, NetServiceDelegate {
    private let name: String
    private let port: Int
    private var service: NetService?
    private var thread: Thread?

    init(name: String, port: Int) {
        self.name = name
        self.port = port
    }

    func start() {
        let thread = Thread { [weak self] in
            guard let self else { return }
            let service = NetService(domain: "", type: "_wired._tcp.", name: self.name, port: Int32(self.port))
            service.delegate = self
            service.schedule(in: .current, forMode: .default)
            service.publish()
            self.service = service
            while !Thread.current.isCancelled {
                RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(1))
            }
            service.stop()
        }
        thread.name = "Bonjour"
        thread.start()
        self.thread = thread
    }

    func stop() {
        thread?.cancel()
    }

    func netServiceDidPublish(_ sender: NetService) {
        Log.info("Advertising \"\(sender.name)\" on the local network with Bonjour")
    }

    func netService(_ sender: NetService, didNotPublish errorDict: [String: NSNumber]) {
        Log.info("Bonjour advertising failed: \(errorDict)")
    }
}
#endif
