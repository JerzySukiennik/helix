// Local link between the iPhone and the Mac: the iPhone streams what it is doing and the Mac shows it on the big screen.
import Foundation
import Network
import Observation

struct LinkFrame: Codable {
    struct Item: Codable {
        var id: String
        var label: String
        var x: Double
        var y: Double
        var muted: Bool
    }

    var title: String
    var q: [Double]
    var yaw: Double
    var pitch: Double
    var roll: Double
    var tracking: Bool
    var items: [Item]
}

@Observable
final class DeviceLink {
    private(set) var connected = false
    private(set) var frame: LinkFrame?
    @ObservationIgnored var provide: (() -> LinkFrame)?
    @ObservationIgnored private var connection: NWConnection?
    @ObservationIgnored private var buffer = Data()
    @ObservationIgnored private var timer: Timer?
    #if os(macOS)
    @ObservationIgnored private var listener: NWListener?
    #else
    @ObservationIgnored private var browser: NWBrowser?
    #endif

    static let service = "_helix._tcp"

    func start() {
        #if os(macOS)
        guard listener == nil, let made = try? NWListener(using: .tcp) else { return }
        made.service = NWListener.Service(name: "Helix", type: Self.service)
        made.newConnectionHandler = { [weak self] incoming in self?.adopt(incoming) }
        made.start(queue: .main)
        listener = made
        #else
        guard browser == nil else { return }
        let made = NWBrowser(for: .bonjour(type: Self.service, domain: nil), using: .tcp)
        made.browseResultsChangedHandler = { [weak self] results, _ in
            guard let self, self.connection == nil, let first = results.first else { return }
            self.adopt(NWConnection(to: first.endpoint, using: .tcp))
        }
        made.start(queue: .main)
        browser = made
        #endif
    }

    private func adopt(_ next: NWConnection) {
        connection?.cancel()
        connection = next
        buffer.removeAll()
        next.stateUpdateHandler = { [weak self, weak next] state in
            guard let self, let next, self.connection === next else { return }
            switch state {
            case .ready:
                self.connected = true
                #if os(iOS)
                self.timer?.invalidate()
                self.timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 15, repeats: true) { [weak self] _ in self?.send() }
                #endif
            case .failed, .cancelled:
                self.drop()
            default:
                break
            }
        }
        next.start(queue: .main)
        #if os(macOS)
        receive(next)
        #endif
    }

    private func drop() {
        timer?.invalidate()
        timer = nil
        connection?.cancel()
        connection = nil
        connected = false
        frame = nil
    }

    private func send() {
        guard let connection, let provide, var data = try? JSONEncoder().encode(provide()) else { return }
        data.append(10)
        connection.send(content: data, completion: .contentProcessed { [weak self] error in
            if error != nil { DispatchQueue.main.async { self?.drop() } }
        })
    }

    private func receive(_ source: NWConnection) {
        source.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self, weak source] data, _, finished, error in
            guard let self, let source, self.connection === source else { return }
            if let data {
                self.buffer.append(data)
                while let end = self.buffer.firstIndex(of: 10) {
                    let line = self.buffer.subdata(in: self.buffer.startIndex..<end)
                    self.buffer.removeSubrange(self.buffer.startIndex...end)
                    if let decoded = try? JSONDecoder().decode(LinkFrame.self, from: line) { self.frame = decoded }
                }
                if self.buffer.count > 1_000_000 { self.buffer.removeAll() }
            }
            if finished || error != nil {
                self.drop()
                return
            }
            self.receive(source)
        }
    }
}
