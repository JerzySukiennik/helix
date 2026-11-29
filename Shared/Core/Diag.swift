// Plain-text report of what the connected AirPods and this device can really do, written to disk for later reading.
import Foundation
import Observation

@Observable
final class Diag {
    static let shared = Diag()
    private(set) var lines: [String] = []
    @ObservationIgnored private let started = Date()

    var fileURL: URL {
        #if os(iOS)
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return dir.appendingPathComponent("diag-ios.txt")
        #else
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Helix")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("diag-mac.txt")
        #endif
    }

    func log(_ text: String) {
        let stamp = String(format: "%6.2f", Date().timeIntervalSince(started))
        let line = "[\(stamp)] \(text)"
        if Thread.isMainThread {
            lines.append(line)
        } else {
            DispatchQueue.main.async { self.lines.append(line) }
        }
    }

    func section(_ title: String) {
        log("=== \(title)")
    }

    func write() {
        let header = "Helix probe \(ISO8601DateFormatter().string(from: started))\n"
        try? (header + lines.joined(separator: "\n") + "\n").write(to: fileURL, atomically: true, encoding: .utf8)
    }
}
