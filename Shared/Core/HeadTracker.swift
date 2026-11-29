// Head pose from the motion sensors in AirPods, with yaw recentering and a manual pose for when no sensor is streaming.
import Foundation
import CoreMotion
import Observation
import simd

struct HeadSample {
    var time = 0.0
    var quaternion = simd_quatd(ix: 0, iy: 0, iz: 0, r: 1)
    var gravity = SIMD3<Double>(0, 0, -1)
    var rotationRate = SIMD3<Double>()
    var acceleration = SIMD3<Double>()
    var forward = SIMD3<Double>(0, 1, 0)
    var up = SIMD3<Double>(0, 0, 1)
    var orientation = simd_quatd(ix: 0, iy: 0, iz: 0, r: 1)
    var yaw = 0.0
    var pitch = 0.0
    var roll = 0.0
}

@Observable
final class HeadTracker: NSObject, CMHeadphoneMotionManagerDelegate {
    enum Source: String { case none, airpods, manual }

    private(set) var source: Source = .none
    private(set) var available = false
    private(set) var connected = false
    private(set) var authorization = "unknown"
    private(set) var sensor = ""
    private(set) var rate = 0.0
    private(set) var sample = HeadSample()
    private(set) var lastError = ""

    @ObservationIgnored var onSample: ((HeadSample) -> Void)?
    @ObservationIgnored private let manager = CMHeadphoneMotionManager()
    @ObservationIgnored private let queue: OperationQueue = {
        let q = OperationQueue()
        q.maxConcurrentOperationCount = 1
        q.qualityOfService = .userInteractive
        return q
    }()
    @ObservationIgnored private var yawOffset = 0.0
    @ObservationIgnored private var wantsCenter = true
    @ObservationIgnored private var count = 0
    @ObservationIgnored private var windowStart = 0.0
    @ObservationIgnored private var latest = HeadSample()
    @ObservationIgnored private let lock = NSLock()

    var current: HeadSample {
        lock.lock()
        defer { lock.unlock() }
        return latest
    }

    func refreshStatus() {
        available = manager.isDeviceMotionAvailable
        switch CMHeadphoneMotionManager.authorizationStatus() {
        case .authorized: authorization = "authorized"
        case .denied: authorization = "denied"
        case .restricted: authorization = "restricted"
        case .notDetermined: authorization = "notDetermined"
        @unknown default: authorization = "unknown"
        }
    }

    func start() {
        refreshStatus()
        manager.delegate = self
        guard manager.isDeviceMotionAvailable, !manager.isDeviceMotionActive else { return }
        manager.startDeviceMotionUpdates(to: queue) { [weak self] motion, error in
            guard let self else { return }
            if let error {
                let text = error.localizedDescription
                DispatchQueue.main.async { self.lastError = text }
            }
            if let motion { self.ingest(motion) }
        }
    }

    func stop() {
        manager.stopDeviceMotionUpdates()
        if source == .airpods { source = .none }
        rate = 0
    }

    func recenter() {
        wantsCenter = true
    }

    func setManual(yaw: Double, pitch: Double, roll: Double = 0) {
        let q = simd_quatd(angle: yaw, axis: SIMD3(0, 0, 1)) * simd_quatd(angle: pitch, axis: SIMD3(1, 0, 0)) * simd_quatd(angle: roll, axis: SIMD3(0, 1, 0))
        var s = HeadSample()
        s.time = ProcessInfo.processInfo.systemUptime
        s.quaternion = q
        s.orientation = q
        s.forward = q.act(SIMD3(0, 1, 0))
        s.up = q.act(SIMD3(0, 0, 1))
        s.yaw = yaw
        s.pitch = pitch
        s.roll = roll
        publish(s, from: .manual)
    }

    func headphoneMotionManagerDidConnect(_ manager: CMHeadphoneMotionManager) {
        DispatchQueue.main.async { self.connected = true }
    }

    func headphoneMotionManagerDidDisconnect(_ manager: CMHeadphoneMotionManager) {
        DispatchQueue.main.async {
            self.connected = false
            self.rate = 0
            if self.source == .airpods { self.source = .none }
        }
    }

    private func ingest(_ m: CMDeviceMotion) {
        let a = m.attitude.quaternion
        let q = simd_quatd(ix: a.x, iy: a.y, iz: a.z, r: a.w)
        var f = q.act(SIMD3(0, 1, 0))
        var u = q.act(SIMD3(0, 0, 1))
        if wantsCenter {
            yawOffset = atan2(-f.x, f.y)
            wantsCenter = false
        }
        let c = simd_quatd(angle: -yawOffset, axis: SIMD3(0, 0, 1))
        f = c.act(f)
        u = c.act(u)
        let r = simd_cross(f, u)
        var s = HeadSample()
        s.time = m.timestamp
        s.quaternion = q
        s.gravity = SIMD3(m.gravity.x, m.gravity.y, m.gravity.z)
        s.rotationRate = SIMD3(m.rotationRate.x, m.rotationRate.y, m.rotationRate.z)
        s.acceleration = SIMD3(m.userAcceleration.x, m.userAcceleration.y, m.userAcceleration.z)
        s.forward = f
        s.up = u
        s.orientation = c * q
        s.yaw = atan2(-f.x, f.y)
        s.pitch = asin(max(-1, min(1, f.z)))
        s.roll = atan2(-r.z, u.z)
        let location: String
        switch m.sensorLocation {
        case .headphoneLeft: location = "left"
        case .headphoneRight: location = "right"
        default: location = "default"
        }
        count += 1
        var measured: Double?
        if windowStart == 0 { windowStart = m.timestamp }
        if m.timestamp - windowStart >= 1 {
            measured = Double(count) / (m.timestamp - windowStart)
            count = 0
            windowStart = m.timestamp
        }
        publish(s, from: .airpods, sensor: location, measured: measured)
    }

    private func publish(_ s: HeadSample, from origin: Source, sensor location: String? = nil, measured: Double? = nil) {
        lock.lock()
        latest = s
        lock.unlock()
        onSample?(s)
        DispatchQueue.main.async {
            self.sample = s
            if self.source != origin { self.source = origin }
            if origin == .airpods, !self.connected { self.connected = true }
            if let location, self.sensor != location { self.sensor = location }
            if let measured { self.rate = measured }
        }
    }
}
