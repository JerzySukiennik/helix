// App-wide state: the list of toys, which screen is open, and the shared audio, head-tracking and AirPods services.
import SwiftUI
import Observation
import simd

enum Toy: String, CaseIterable, Identifiable {
    case stage, song, worlds, compare, head, gestures, games, tilt, hearing, mic

    var id: String { rawValue }

    var group: String {
        switch self {
        case .stage, .song, .worlds, .compare: "Spatial"
        case .head, .gestures, .games, .tilt: "Head"
        case .hearing, .mic: "Tests"
        }
    }

    var title: String {
        switch self {
        case .stage: "Stage"
        case .song: "Inside the Song"
        case .worlds: "Worlds"
        case .compare: "Mono Stereo Spatial"
        case .head: "Head"
        case .gestures: "Gestures"
        case .games: "Games"
        case .tilt: "Tilt"
        case .hearing: "Hearing"
        case .mic: "Microphone"
        }
    }

    var subtitle: String {
        switch self {
        case .stage: "Place sounds around you"
        case .song: "Stand between the instruments"
        case .worlds: "Real places, full sphere"
        case .compare: "Hear the difference"
        case .head: "Live motion from your AirPods"
        case .gestures: "Nod, shake, tilt"
        case .games: "Play with your ears"
        case .tilt: "An instrument you play by moving"
        case .hearing: "Range, balance, fit"
        case .mic: "AirPods against iPhone"
        }
    }

    var meta: String {
        switch self {
        case .stage: "4 sources"
        case .song: "12 songs"
        case .worlds: "6 places"
        case .compare: "A B C"
        case .head: "live"
        case .gestures: "3 moves"
        case .games: "3 games"
        case .tilt: "cello"
        case .hearing: "3 tests"
        case .mic: "compare"
        }
    }

    static let groups = ["Spatial", "Head", "Tests"]
}

enum Tab: String, CaseIterable, Identifiable {
    case lab, show, cockpit, mirror

    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var symbol: String {
        switch self {
        case .lab: "circle.circle"
        case .show: "play"
        case .cockpit: "gauge.with.needle"
        case .mirror: "iphone"
        }
    }
}

@Observable
final class AudioHub {
    let head = HeadTracker()
    private(set) var lastGesture: HeadGesture?
    private(set) var gestureCount = 0
    @ObservationIgnored let engine = SpatialEngine()
    @ObservationIgnored let gestures = GestureDetector()
    @ObservationIgnored var followsHead = true
    @ObservationIgnored var onGesture: ((HeadGesture) -> Void)?
    @ObservationIgnored private var active = false

    init() {
        head.onSample = { [weak self] sample in
            guard let self else { return }
            if self.followsHead { self.engine.setListener(forward: sample.forward, up: sample.up) }
            self.gestures.feed(sample)
        }
        gestures.onGesture = { [weak self] gesture in
            DispatchQueue.main.async {
                guard let self else { return }
                self.lastGesture = gesture
                self.gestureCount += 1
                self.onGesture?(gesture)
            }
        }
    }

    func activate() {
        guard !active else { return }
        active = true
        _ = SpatialEngine.activateSession()
        head.start()
    }

    func setFollowsHead(_ value: Bool) {
        followsHead = value
        if !value { engine.resetListener() }
    }

    func clearScene() {
        engine.removeAll()
        engine.detachDirect()
        onGesture = nil
        setFollowsHead(true)
    }
}

@Observable
final class AppModel {
    var tab: Tab = .lab
    var openToy: Toy?
    var revealed = false
    var origin: CGRect = .zero
    var frames: [Toy: CGRect] = [:]
    var showProbe = false
    let hub = AudioHub()
    let pods = PodsStatus()
    let media = MediaStore()
    let link = DeviceLink()
    var mirrorItems: [FieldItem] = []
    private(set) var lively = false
    @ObservationIgnored private var started = false
    @ObservationIgnored private var rest: DispatchWorkItem?

    func wake() {
        if !lively { lively = true }
        rest?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.lively = false }
        rest = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: work)
    }

    var tabs: [Tab] {
        #if os(macOS)
        return link.connected ? Tab.allCases : [.lab, .show, .cockpit]
        #else
        return [.lab, .show, .cockpit]
        #endif
    }

    func start() {
        media.reload()
        hub.activate()
        pods.start()
        guard !started else { return }
        started = true
        link.provide = { [unowned self] in
            let s = self.hub.head.current
            let q = s.orientation
            return LinkFrame(title: self.openToy?.title ?? self.tab.title, q: [q.imag.x, q.imag.y, q.imag.z, q.real],
                             yaw: s.yaw, pitch: s.pitch, roll: s.roll, tracking: self.hub.head.source == .airpods,
                             items: self.mirrorItems.map { LinkFrame.Item(id: $0.id, label: $0.label, x: $0.x, y: $0.y, muted: $0.muted) })
        }
        link.start()
    }

    func open(_ toy: Toy) {
        guard openToy == nil else { return }
        origin = frames[toy] ?? .zero
        revealed = false
        openToy = toy
        DispatchQueue.main.async {
            withAnimation(Theme.reveal) { self.revealed = true }
        }
    }

    func close() {
        guard openToy != nil else { return }
        withAnimation(Theme.reveal) {
            revealed = false
        } completion: {
            self.openToy = nil
            self.hub.clearScene()
            self.wake()
        }
    }
}
