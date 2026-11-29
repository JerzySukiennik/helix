// Live state of the connected AirPods: name, battery, listening mode and in-ear status, from whatever each platform exposes.
import Foundation
import Observation
#if os(macOS)
import IOBluetooth
#else
import AVFoundation
import MediaPlayer
#endif

enum ListeningMode: Int, CaseIterable, Identifiable {
    case off = 1
    case noiseCancellation = 2
    case transparency = 3
    case adaptive = 4

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .off: "Off"
        case .noiseCancellation: "Noise Cancellation"
        case .transparency: "Transparency"
        case .adaptive: "Adaptive"
        }
    }

    var short: String {
        switch self {
        case .off: "Off"
        case .noiseCancellation: "Cancel"
        case .transparency: "Transp."
        case .adaptive: "Adaptive"
        }
    }

    static let order: [ListeningMode] = [.off, .transparency, .adaptive, .noiseCancellation]
}

struct BatteryReading: Identifiable {
    let id = UUID()
    let time: Date
    let left: Int?
    let right: Int?
    let pod: Int?
}

@Observable
final class PodsStatus {
    private(set) var connected = false
    private(set) var name = "AirPods"
    private(set) var left: Int?
    private(set) var right: Int?
    private(set) var pod: Int?
    private(set) var mode: ListeningMode?
    private(set) var modes: [ListeningMode] = []
    private(set) var canSwitch = false
    private(set) var leftInEar: Bool?
    private(set) var rightInEar: Bool?
    private(set) var history: [BatteryReading] = []

    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var lastLogged = Date.distantPast
    #if os(iOS)
    @ObservationIgnored private var controller: NSObject?
    @ObservationIgnored private var route: NSObject?
    #endif

    var modeLabel: String {
        guard connected else { return "Not connected" }
        return mode?.label ?? "Connected"
    }

    func start() {
        guard timer == nil else { return }
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in self?.refresh() }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func level(_ value: Int?) -> Int? {
        guard let value, value > 0, value <= 100 else { return nil }
        return value
    }

    private func record() {
        guard connected, left != nil || right != nil, Date().timeIntervalSince(lastLogged) > 60 else { return }
        lastLogged = Date()
        history.append(BatteryReading(time: lastLogged, left: left, right: right, pod: pod))
        if history.count > 720 { history.removeFirst(history.count - 720) }
    }

    #if os(macOS)
    func refresh() {
        guard let device = PlatformProbe.pods() else {
            if connected { connected = false }
            return
        }
        connected = true
        name = device.name ?? "AirPods"
        left = level(Runtime.number(device, "batteryPercentLeft"))
        right = level(Runtime.number(device, "batteryPercentRight"))
        pod = level(Runtime.number(device, "batteryPercentCase"))
        if left == nil, right == nil, let single = level(Runtime.number(device, "batteryPercentSingle")) {
            left = single
            right = single
        }
        canSwitch = Runtime.flag(device, "isANCSupported") && Runtime.responds(device, "setListeningMode:")
        mode = Runtime.number(device, "listeningMode").flatMap(ListeningMode.init(rawValue:))
        modes = canSwitch ? ListeningMode.order : []
        record()
    }

    func set(_ target: ListeningMode) {
        guard let device = PlatformProbe.pods() else { return }
        if Runtime.set(device, "listeningMode", NSNumber(value: target.rawValue)) { mode = target }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in self?.refresh() }
    }
    #else
    private static func parse(_ raw: String) -> ListeningMode? {
        let s = raw.lowercased()
        if s.contains("noise") { return .noiseCancellation }
        if s.contains("transparen") { return .transparency }
        if s.contains("auto") || s.contains("adaptive") { return .adaptive }
        if s.contains("normal") || s.contains("off") { return .off }
        return nil
    }

    func refresh() {
        let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
        let bluetooth = outputs.first { [.bluetoothA2DP, .bluetoothHFP, .bluetoothLE].contains($0.portType) }
        guard let bluetooth else {
            if connected { connected = false }
            return
        }
        connected = true
        name = bluetooth.portName
        let defaults = UserDefaults.standard
        if controller == nil {
            if defaults.bool(forKey: "routingTried"), !defaults.bool(forKey: "routingWorked") { return }
            guard let cls = NSClassFromString("MPAVRoutingController") as? NSObject.Type else { return }
            defaults.set(true, forKey: "routingTried")
            defaults.synchronize()
            let made = cls.init()
            Runtime.set(made, "discoveryMode", 1)
            controller = made
        }
        guard let controller, let picked = Runtime.value(controller, "pickedRoute") as? NSObject else {
            defaults.set(true, forKey: "routingWorked")
            return
        }
        route = picked
        if let battery = Runtime.value(picked, "batteryLevel") as? NSObject {
            left = level(percent(battery, "leftPercentage"))
            right = level(percent(battery, "rightPercentage"))
            pod = level(percent(battery, "casePercentage"))
            if left == nil, right == nil, let single = level(percent(battery, "singlePercentage")) {
                left = single
                right = single
            }
        }
        let raw = (Runtime.value(picked, "availableBluetoothListeningModes") as? [String]) ?? []
        raw_modes = raw
        modes = ListeningMode.order.filter { m in raw.contains { Self.parse($0) == m } }
        canSwitch = modes.count > 1 && Runtime.responds(picked, "setBluetoothListeningMode:error:")
        mode = (Runtime.value(picked, "bluetoothListeningMode") as? String).flatMap(Self.parse)
        defaults.set(true, forKey: "routingWorked")
        record()
    }

    @ObservationIgnored private var raw_modes: [String] = []

    private func percent(_ battery: NSObject, _ key: String) -> Int? {
        guard let n = Runtime.value(battery, key) as? NSNumber else { return nil }
        let v = n.doubleValue
        return Int((v <= 1 ? v * 100 : v).rounded())
    }

    func set(_ target: ListeningMode) {
        guard let route, let raw = raw_modes.first(where: { Self.parse($0) == target }) else { return }
        let selector = NSSelectorFromString("setBluetoothListeningMode:error:")
        guard route.responds(to: selector), let method = class_getInstanceMethod(type(of: route), selector) else { return }
        typealias Setter = @convention(c) (AnyObject, Selector, NSString, AutoreleasingUnsafeMutablePointer<NSError?>?) -> Bool
        let call = unsafeBitCast(method_getImplementation(method), to: Setter.self)
        var error: NSError?
        if call(route, selector, raw as NSString, &error) { mode = target }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in self?.refresh() }
    }
    #endif
}
