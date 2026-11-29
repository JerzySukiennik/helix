// Games: three short games played by ear. Find a hidden sound with your head, catch a mosquito before it lands, and point to where a knock came from.
import SwiftUI
import AVFoundation
import Observation
import simd

@Observable
final class GamesModel {
    enum Game: String, CaseIterable {
        case seek, snatch, point

        var title: String {
            switch self {
            case .seek: "Seek"
            case .snatch: "Catch"
            case .point: "Point"
            }
        }

        var rule: String {
            switch self {
            case .seek: "A sound hides somewhere around you. Turn your head until you face it."
            case .snatch: "A mosquito is coming. Face it before it reaches you."
            case .point: "A knock comes from one of eight directions. Keep your head still and tap where it was."
            }
        }

        var rounds: Int { self == .point ? 10 : 8 }
    }

    var game: Game = .seek
    var running = false
    var round = 0
    var aim = 0.0
    var message = ""
    var summary = ""
    var hint = true
    var reveal: Int?
    var picked: Int?
    var locked = false
    var targetYaw = 0.0
    var targetShown = false
    @ObservationIgnored private weak var hub: AudioHub?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var azimuth = 0.0
    @ObservationIgnored private var elevation = 0.0
    @ObservationIgnored private var roundStart = Date()
    @ObservationIgnored private var facingSince: Date?
    @ObservationIgnored private var scores: [Double] = []
    @ObservationIgnored private var mixups = 0
    @ObservationIgnored private var direction = 0
    @ObservationIgnored private var loaded: Set<String> = []
    @ObservationIgnored private let voices = ["blackbird", "clock", "wind_chime", "cuckoo"]

    func setup(_ hub: AudioHub) {
        self.hub = hub
        hub.engine.setRoom(0.25)
        message = game.rule
    }

    private func load(_ name: String, loops: Bool) -> Bool {
        guard let hub else { return false }
        if loaded.contains(name) { return true }
        guard let url = MediaStore.file("Sounds/\(name).m4a"), let buffer = try? SpatialEngine.monoBuffer(url: url) else { return false }
        hub.engine.addSource(id: name, buffer: buffer, loops: loops)
        loaded.insert(name)
        return true
    }

    func select(_ next: Game) {
        stop()
        game = next
        message = next.rule
        summary = ""
    }

    func start() {
        guard let hub else { return }
        stop()
        hub.engine.start()
        _ = load("desk_bell", loops: false)
        hub.engine.sources["desk_bell"]?.position = SIMD3(0, 0.4, -0.8)
        hub.engine.sources["desk_bell"]?.gain = 0.7
        scores = []
        mixups = 0
        round = 0
        summary = ""
        running = true
        hub.setFollowsHead(game != .point)
        if game != .point { hub.head.recenter() }
        next()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        hub?.engine.pause()
        running = false
        reveal = nil
        picked = nil
        targetShown = false
        aim = 0
    }

    private func facing() -> (yaw: Double, angle: Double) {
        guard let hub else { return (0, 180) }
        let f = hub.head.current.forward
        let a = azimuth * .pi / 180, e = elevation * .pi / 180
        let target = SIMD3(sin(a) * cos(e), cos(a) * cos(e), sin(e))
        let dot = max(-1, min(1, simd_dot(simd_normalize(f), target)))
        return (hub.head.current.yaw, acos(dot) * 180 / .pi)
    }

    private func next() {
        guard let hub, running else { return }
        if round >= game.rounds {
            finish()
            return
        }
        round += 1
        reveal = nil
        picked = nil
        locked = false
        targetShown = false
        facingSince = nil
        roundStart = Date()
        switch game {
        case .seek:
            let name = voices[(round - 1) % voices.count]
            guard load(name, loops: true) else {
                message = "Sounds are not on this device yet."
                running = false
                return
            }
            let now = -hub.head.current.yaw * 180 / .pi
            repeat { azimuth = Double.random(in: -165...165) } while abs(wrap(azimuth - now)) < 45
            elevation = Double.random(in: -12...28)
            hub.engine.sources[name]?.position = WorldsModel.position(azimuth: azimuth, elevation: elevation, distance: 3)
            hub.engine.play(name)
            message = "Round \(round) of \(game.rounds). Where is it?"
            tick { [weak self] in self?.seekStep(name) }
        case .snatch:
            guard load("mosquito", loops: true) else {
                message = "Sounds are not on this device yet."
                running = false
                return
            }
            azimuth = Double.random(in: -170...170)
            elevation = Double.random(in: -5...25)
            hub.engine.sources["mosquito"]?.position = WorldsModel.position(azimuth: azimuth, elevation: elevation, distance: 7)
            hub.engine.play("mosquito")
            message = "Round \(round) of \(game.rounds). It is coming."
            tick { [weak self] in self?.snatchStep() }
        case .point:
            guard load("knock", loops: false) else {
                message = "Sounds are not on this device yet."
                running = false
                return
            }
            direction = Int.random(in: 0..<8)
            message = "Round \(round) of \(game.rounds). Where was the knock?"
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.knock() }
        }
    }

    private func tick(_ step: @escaping () -> Void) {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30, repeats: true) { _ in step() }
    }

    private func wrap(_ degrees: Double) -> Double {
        var d = degrees
        while d > 180 { d -= 360 }
        while d < -180 { d += 360 }
        return d
    }

    private func held(_ inside: Bool, for seconds: Double) -> Bool {
        guard inside else {
            facingSince = nil
            return false
        }
        if facingSince == nil { facingSince = Date() }
        return Date().timeIntervalSince(facingSince!) >= seconds
    }

    private func seekStep(_ name: String) {
        let state = facing()
        aim = max(0, 1 - state.angle / 120)
        targetYaw = azimuth * .pi / 180
        if held(state.angle < 10, for: 0.5) {
            let time = Date().timeIntervalSince(roundStart)
            scores.append(time)
            win(String(format: "Found in %.1f s", time), stopping: name)
        }
    }

    private func snatchStep() {
        guard let hub else { return }
        let length = max(3.6, 7.5 - Double(round) * 0.45)
        let u = Date().timeIntervalSince(roundStart) / length
        let distance = 7 - 6.6 * min(1, u)
        hub.engine.sources["mosquito"]?.position = WorldsModel.position(azimuth: azimuth, elevation: elevation, distance: distance)
        let state = facing()
        aim = max(0, 1 - state.angle / 120)
        targetYaw = azimuth * .pi / 180
        if held(state.angle < 15, for: 0.55) {
            scores.append(1)
            win("Caught", stopping: "mosquito")
        } else if u >= 1 {
            scores.append(0)
            timer?.invalidate()
            hub.engine.pause("mosquito")
            targetShown = true
            message = "It got you."
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.3) { [weak self] in self?.next() }
        }
    }

    private func win(_ text: String, stopping name: String) {
        timer?.invalidate()
        hub?.engine.pause(name)
        hub?.engine.play("desk_bell")
        targetShown = true
        message = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.3) { [weak self] in self?.next() }
    }

    func knock() {
        guard let hub, running, game == .point else { return }
        hub.engine.sources["knock"]?.position = WorldsModel.position(azimuth: Double(direction) * 45, elevation: 0, distance: 2)
        hub.engine.play("knock")
    }

    func pick(_ index: Int) {
        guard running, game == .point, !locked else { return }
        locked = true
        picked = index
        reveal = direction
        let right = index == direction
        scores.append(right ? 1 : 0)
        if !right, index == (12 - direction) % 8 { mixups += 1 }
        if right { hub?.engine.play("desk_bell") }
        message = right ? "Right." : "It was \(Self.names[direction])."
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in self?.next() }
    }

    static let names = ["in front", "front right", "to the right", "back right", "behind", "back left", "to the left", "front left"]

    private func finish() {
        timer?.invalidate()
        hub?.engine.pause()
        running = false
        switch game {
        case .seek:
            let mean = scores.reduce(0, +) / Double(max(1, scores.count))
            summary = String(format: "%.1f s", mean)
            message = "Average time to find a sound. Fastest: " + String(format: "%.1f s", scores.min() ?? 0)
        case .snatch:
            summary = "\(Int(scores.reduce(0, +))) of \(game.rounds)"
            message = "Mosquitoes caught."
        case .point:
            summary = "\(Int(scores.reduce(0, +))) of \(game.rounds)"
            message = mixups > 0 ? "Correct. \(mixups) of your misses mixed up front and back, the hardest thing for ears to tell apart." : "Correct directions."
        }
    }

    func teardown() {
        stop()
    }
}

struct GamesToy: View {
    @Environment(AppModel.self) private var app
    @State private var model = GamesModel()
    @State private var manual = 0.0

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 10) {
            Segmented(options: GamesModel.Game.allCases.map { ($0, $0.title) },
                      selection: Binding(get: { model.game }, set: { model.select($0) }))
                .cascade(1)

            ZStack {
                if model.game == .point {
                    pointRing
                } else {
                    AimDial(aim: model.hint || model.targetShown ? model.aim : 0, target: model.targetShown ? model.targetYaw : nil)
                }
                if !model.running, !model.summary.isEmpty {
                    Text(model.summary).font(.mono(40, .medium)).padding(.horizontal, 18).padding(.vertical, 8).card(16, fill: Theme.card)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(minHeight: 260, maxHeight: 440)
            .card(22)
            .gesture(
                DragGesture()
                    .onChanged { g in
                        guard app.hub.head.source != .airpods, model.game != .point else { return }
                        app.hub.head.setManual(yaw: manual - g.translation.width / 110, pitch: 0)
                    }
                    .onEnded { g in manual -= g.translation.width / 110 }
            )
            .cascade(2)

            Text(model.message)
                .font(.ui(14))
                .foregroundStyle(Theme.dim)
                .frame(maxWidth: .infinity, minHeight: 40, alignment: .topLeading)
                .padding(.horizontal, 6)
                .contentTransition(.opacity)
                .animation(Theme.quick, value: model.message)
                .cascade(3)

            if model.game != .point {
                if app.hub.head.source != .airpods {
                    Row(title: "No head tracking: drag the dial to turn") { EmptyView() }
                }
                Row(title: "Show how close I am") { Switch(isOn: $model.hint) }
            } else if model.running {
                PrimaryButton(title: "Hear it again", filled: false) { model.knock() }
            }
            Spacer(minLength: 0)
            PrimaryButton(title: model.running ? "Stop" : "Start") {
                if model.running { model.stop() } else { model.start() }
            }
            .cascade(4)
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 12)
        .onAppear { model.setup(app.hub) }
        .onDisappear { model.teardown() }
    }

    private var pointRing: some View {
        GeometryReader { geo in
            let r = min(geo.size.width, geo.size.height) * 0.36
            let c = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
            ZStack {
                Circle().stroke(Theme.ink.opacity(0.14), lineWidth: 1).frame(width: r * 2, height: r * 2).position(c)
                Canvas { context, _ in
                    let head = StrokeStyle(lineWidth: 1.6, lineCap: .round)
                    context.stroke(Path(ellipseIn: CGRect(x: c.x - 13, y: c.y - 13, width: 26, height: 26)), with: .color(Theme.ink), style: head)
                    var nose = Path()
                    nose.move(to: CGPoint(x: c.x, y: c.y - 13))
                    nose.addLine(to: CGPoint(x: c.x, y: c.y - 21))
                    context.stroke(nose, with: .color(Theme.ink), style: head)
                }
                .allowsHitTesting(false)
                ForEach(0..<8, id: \.self) { i in
                    let a = Double(i) * .pi / 4
                    Button { model.pick(i) } label: {
                        Circle()
                            .fill(model.reveal == i ? Theme.accent : (model.picked == i ? Theme.control : Theme.raised))
                            .frame(width: 44, height: 44)
                            .overlay(Circle().stroke(Theme.faint, lineWidth: model.picked == i ? 1.5 : 0))
                    }
                    .buttonStyle(PressStyle(scale: 0.9))
                    .position(x: c.x + sin(a) * r, y: c.y - cos(a) * r)
                }
            }
        }
    }
}

struct AimDial: View {
    @Environment(AppModel.self) private var app
    let aim: Double
    let target: Double?

    var body: some View {
        let yaw = app.hub.head.sample.yaw
        Canvas { context, size in
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            let r = min(size.width, size.height) * 0.38
            context.stroke(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)), with: .color(Theme.ink.opacity(0.14)), style: StrokeStyle(lineWidth: 1))
            let inner = r * (1 - 0.82 * aim)
            context.stroke(Path(ellipseIn: CGRect(x: c.x - inner, y: c.y - inner, width: inner * 2, height: inner * 2)),
                           with: .color(aim > 0.9 ? Theme.accent : Theme.ink.opacity(0.5)), style: StrokeStyle(lineWidth: 1.5))
            let head = StrokeStyle(lineWidth: 1.6, lineCap: .round)
            context.stroke(Path(ellipseIn: CGRect(x: c.x - 13, y: c.y - 13, width: 26, height: 26)), with: .color(Theme.ink), style: head)
            let nx = -sin(yaw), ny = -cos(yaw)
            var nose = Path()
            nose.move(to: CGPoint(x: c.x + nx * 13, y: c.y + ny * 13))
            nose.addLine(to: CGPoint(x: c.x + nx * 21, y: c.y + ny * 21))
            context.stroke(nose, with: .color(Theme.ink), style: head)
            if let target {
                let p = CGPoint(x: c.x + sin(target) * r, y: c.y - cos(target) * r)
                context.fill(Path(ellipseIn: CGRect(x: p.x - 7, y: p.y - 7, width: 14, height: 14)), with: .color(Theme.accent))
            }
        }
    }
}
