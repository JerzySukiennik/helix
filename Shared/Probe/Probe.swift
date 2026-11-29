// Guided hardware test: walks the wearer through a few head moves and listening checks and records what the AirPods report.
import Foundation
import AVFoundation
import Observation
import simd

@Observable
final class Probe {
    var prompt = "Włóż AirPodsy do uszu\ni naciśnij Start"
    var note = ""
    var running = false
    var finished = false
    var question: String?
    var answers: [String] = []
    var progress = 0.0

    let head = HeadTracker()
    @ObservationIgnored let audio = SpatialEngine()
    @ObservationIgnored let diag = Diag.shared
    @ObservationIgnored let scanner = ProximityScanner()
    @ObservationIgnored private var pending: CheckedContinuation<String, Never>?
    @ObservationIgnored private var orbit: Timer?

    func start() {
        guard !running else { return }
        running = true
        finished = false
        Task { @MainActor in
            await run()
            running = false
            finished = true
        }
    }

    func reply(_ answer: String) {
        question = nil
        pending?.resume(returning: answer)
        pending = nil
    }

    @MainActor
    private func ask(_ text: String, _ options: [String]) async -> String {
        answers = options
        question = text
        let answer = await withCheckedContinuation { pending = $0 }
        diag.log("answer: \(text) -> \(answer)")
        return answer
    }

    @MainActor
    private func hold(_ text: String, _ seconds: Double, note extra: String = "") async {
        prompt = text
        note = extra
        try? await Task.sleep(for: .seconds(seconds))
    }

    private func logSample(_ label: String) {
        let s = head.current
        let q = s.quaternion
        diag.log(String(format: "%@: yaw %.1f pitch %.1f roll %.1f | q %.3f %.3f %.3f %.3f | g %.2f %.2f %.2f | f %.2f %.2f %.2f",
                        label, s.yaw * 57.2958, s.pitch * 57.2958, s.roll * 57.2958,
                        q.imag.x, q.imag.y, q.imag.z, q.real, s.gravity.x, s.gravity.y, s.gravity.z, s.forward.x, s.forward.y, s.forward.z))
    }

    @MainActor
    private func capture(_ text: String, label: String) async {
        await hold(text, 1.6, note: "trzymaj")
        for _ in 0..<3 {
            logSample(label)
            try? await Task.sleep(for: .seconds(0.45))
        }
    }

    @MainActor
    private func run() async {
        diag.section("system")
        let info = ProcessInfo.processInfo
        diag.log("os \(info.operatingSystemVersionString) | \(PlatformProbe.model())")
        let sessionError = SpatialEngine.activateSession()
        if !sessionError.isEmpty { diag.log("session error: \(sessionError)") }
        PlatformProbe.route(diag)
        progress = 0.05

        diag.section("head tracking")
        head.refreshStatus()
        diag.log("available \(head.available) | auth \(head.authorization)")
        head.onSample = { [weak self] s in self?.audio.setListener(forward: s.forward, up: s.up) }
        head.start()
        await hold("Sprawdzam czujniki\nw słuchawkach", 3)
        head.refreshStatus()
        diag.log("after start: available \(head.available) | auth \(head.authorization) | source \(head.source.rawValue) | connected \(head.connected) | rate \(String(format: "%.1f", head.rate)) Hz | sensor \(head.sensor) | error \(head.lastError)")
        let tracking = head.source == .airpods
        progress = 0.15

        if tracking {
            await hold("Patrz prosto przed siebie", 2.5)
            head.recenter()
            try? await Task.sleep(for: .seconds(0.4))
            logSample("straight")
            await capture("Obróć głowę w LEWO", label: "left")
            await hold("Wróć na wprost", 1.6)
            await capture("Spójrz w GÓRĘ", label: "up")
            await hold("Wróć na wprost", 1.6)
            await capture("Przechyl głowę\ndo PRAWEGO ramienia", label: "tiltRight")
            await hold("Wróć na wprost", 1.6)
            logSample("straightAgain")
            diag.log("rate \(String(format: "%.1f", head.rate)) Hz | sensor \(head.sensor)")
        } else {
            diag.log("no head samples, skipping guided moves")
        }
        progress = 0.4

        diag.section("spatial audio")
        if let url = MediaStore.file("Show/n04.m4a") {
            do {
                let source = try audio.addSource(id: "voice", url: url)
                source.position = SIMD3(0, 0, -1.5)
                head.recenter()
                audio.play()
                diag.log("engine running \(audio.isRunning) | error \(audio.lastError) | out \(audio.engine.outputNode.outputFormat(forBus: 0))")
                if tracking {
                    await hold("Głos jest przed Tobą.\nPokręć głową w lewo i w prawo", 9, note: "głos powinien zostać w miejscu, jak głośnik stojący w pokoju")
                    _ = await ask("Czy głos stał w miejscu,\ngdy kręciłeś głową?", ["Tak", "Nie, chodził za głową", "Uciekał w złą stronę"])
                }
                let begin = Date()
                orbit = Timer.scheduledTimer(withTimeInterval: 1.0 / 60, repeats: true) { _ in
                    let a = Float(Date().timeIntervalSince(begin)) * 0.785
                    source.position = SIMD3(sin(a) * 1.5, 0, -cos(a) * 1.5)
                }
                await hold("Teraz głos okrąża Twoją głowę.\nTrzymaj głowę nieruchomo", 9, note: "zaczyna z przodu i idzie w prawo")
                orbit?.invalidate()
                orbit = nil
                _ = await ask("Jak słyszałeś okrążenie?", ["Dookoła, też za plecami", "Tylko lewo i prawo", "Nic się nie ruszało"])
                audio.pause()
            } catch {
                diag.log("audio error: \(error.localizedDescription)")
            }
        } else {
            diag.log("test voice missing: Media/Show/n04.m4a")
        }
        PlatformProbe.route(diag)
        diag.write()
        progress = 0.6

        diag.section("bluetooth beacons")
        scanner.start()
        await hold("Słucham, co AirPodsy\nnadają przez Bluetooth", 7)
        scanner.stop()
        diag.log("scanner state \(scanner.state) | adverts \(scanner.total) | apple packets \(scanner.packets.count)")
        var types: [UInt8: Int] = [:]
        for p in scanner.packets.values { types[p.type, default: 0] += 1 }
        diag.log("apple types: " + types.sorted { $0.key < $1.key }.map { String(format: "0x%02x x%d", $0.key, $0.value) }.joined(separator: ", "))
        for p in scanner.packets.values.filter({ $0.type == 0x07 }).sorted(by: { $0.rssi > $1.rssi }).prefix(12) {
            diag.log("0x07 rssi \(p.rssi) n\(p.count) \(p.name) \(p.hex)")
        }
        diag.write()
        progress = 0.75

        diag.section("device control")
        prompt = "Sprawdzam ukryte funkcje.\nTryb słuchania może się\nna chwilę przełączyć"
        note = ""
        await PlatformProbe.control(diag)
        diag.write()
        progress = 1

        head.stop()
        audio.stop()
        prompt = "Gotowe"
        note = "Napisz Claude'owi, że test zrobiony"
    }
}
