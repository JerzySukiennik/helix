// Worlds: six places built from real recordings, each sound fixed at its own spot in the sphere around you.
import SwiftUI
import AVFoundation
import Observation

struct WorldSpot {
    enum Kind {
        case loop
        case bed
        case random(ClosedRange<Double>, Double)
        case pass(Double, Double, ClosedRange<Double>)
    }

    let file: String
    let label: String
    let azimuth: Double
    let elevation: Double
    let distance: Double
    var gain: Float = 1
    var kind: Kind = .loop
}

struct World: Identifiable {
    let id: String
    let name: String
    let line: String
    let spots: [WorldSpot]

    static let all: [World] = [
        World(id: "forest", name: "Forest", line: "Morning in the woods", spots: [
            WorldSpot(file: "forest_bed", label: "Birds", azimuth: 0, elevation: 12, distance: 7, kind: .bed),
            WorldSpot(file: "forest_wind", label: "Wind", azimuth: 180, elevation: 35, distance: 8, gain: 0.8, kind: .bed),
            WorldSpot(file: "stream", label: "Stream", azimuth: -80, elevation: -18, distance: 3.5, gain: 0.9),
            WorldSpot(file: "blackbird", label: "Blackbird", azimuth: 38, elevation: 34, distance: 5),
            WorldSpot(file: "cuckoo", label: "Cuckoo", azimuth: -150, elevation: 15, distance: 9, kind: .random(12...28, 25)),
            WorldSpot(file: "woodpecker", label: "Woodpecker", azimuth: 112, elevation: 30, distance: 8, kind: .random(16...34, 15))
        ]),
        World(id: "storm", name: "Storm", line: "Under a roof in the rain", spots: [
            WorldSpot(file: "rain_bed", label: "Rain", azimuth: 0, elevation: 15, distance: 6, kind: .bed),
            WorldSpot(file: "rain_roof", label: "Roof", azimuth: 0, elevation: 80, distance: 2.6, gain: 0.9),
            WorldSpot(file: "drips", label: "Gutter", azimuth: 124, elevation: -12, distance: 2.4, gain: 0.8),
            WorldSpot(file: "thunder_far", label: "Thunder", azimuth: -60, elevation: 25, distance: 12, gain: 1.6, kind: .random(14...30, 180)),
            WorldSpot(file: "thunder_near", label: "Strike", azimuth: 70, elevation: 45, distance: 8, gain: 1.5, kind: .random(38...75, 180))
        ]),
        World(id: "campfire", name: "Campfire", line: "A summer night by the fire", spots: [
            WorldSpot(file: "fire", label: "Fire", azimuth: 0, elevation: -22, distance: 1.7, gain: 1.1),
            WorldSpot(file: "crickets", label: "Crickets", azimuth: 180, elevation: -4, distance: 9, kind: .bed),
            WorldSpot(file: "frogs", label: "Frogs", azimuth: -140, elevation: -8, distance: 10, gain: 0.8),
            WorldSpot(file: "owl", label: "Owl", azimuth: 150, elevation: 35, distance: 11, gain: 1.3, kind: .random(18...40, 40)),
            WorldSpot(file: "dog_far", label: "Dog", azimuth: 70, elevation: 0, distance: 12, gain: 0.9, kind: .random(35...70, 20))
        ]),
        World(id: "seaside", name: "Seaside", line: "Feet in the sand", spots: [
            WorldSpot(file: "waves", label: "Waves", azimuth: 0, elevation: -8, distance: 8, gain: 1.1, kind: .bed),
            WorldSpot(file: "seagulls", label: "Gulls", azimuth: 20, elevation: 50, distance: 9, kind: .random(9...22, 90)),
            WorldSpot(file: "wind_chime", label: "Chimes", azimuth: 140, elevation: 20, distance: 4, gain: 0.7),
            WorldSpot(file: "ship_horn", label: "Ship", azimuth: -25, elevation: 0, distance: 12, gain: 1.2, kind: .random(45...85, 10))
        ]),
        World(id: "city", name: "City", line: "A street corner", spots: [
            WorldSpot(file: "traffic", label: "Street", azimuth: 0, elevation: 0, distance: 8, kind: .bed),
            WorldSpot(file: "tram", label: "Tram", azimuth: -95, elevation: 0, distance: 7, gain: 1.2, kind: .pass(-95, 95, 40...70)),
            WorldSpot(file: "footsteps_street", label: "Steps", azimuth: 125, elevation: -25, distance: 2.4, kind: .pass(125, -70, 25...45)),
            WorldSpot(file: "bike_bell", label: "Bike", azimuth: 60, elevation: -5, distance: 4, kind: .random(20...42, 80)),
            WorldSpot(file: "church_bells", label: "Bells", azimuth: -160, elevation: 25, distance: 12, gain: 0.9)
        ]),
        World(id: "cafe", name: "Café", line: "A table by the window", spots: [
            WorldSpot(file: "cafe_bed", label: "Room", azimuth: 0, elevation: 0, distance: 5, kind: .bed),
            WorldSpot(file: "espresso", label: "Espresso", azimuth: 62, elevation: 0, distance: 4, kind: .random(26...52, 8)),
            WorldSpot(file: "cups", label: "Cups", azimuth: -40, elevation: -10, distance: 3, kind: .random(7...16, 120)),
            WorldSpot(file: "door_bell", label: "Door", azimuth: -150, elevation: 5, distance: 7, kind: .random(30...60, 5)),
            WorldSpot(file: "clock", label: "Clock", azimuth: 168, elevation: 30, distance: 3, gain: 0.6),
            WorldSpot(file: "page", label: "Book", azimuth: 0, elevation: -45, distance: 0.6, gain: 0.7, kind: .random(12...24, 6))
        ])
    ]
}

@Observable
final class WorldsModel {
    var world: World?
    var items: [FieldItem] = []
    var loading = false
    var playing = false
    @ObservationIgnored private weak var hub: AudioHub?
    @ObservationIgnored private var timers: [Timer] = []
    @ObservationIgnored private var token = 0

    func setup(_ hub: AudioHub) {
        self.hub = hub
        hub.engine.setRoom(0.3)
    }

    static func position(azimuth: Double, elevation: Double, distance: Double) -> SIMD3<Float> {
        let a = azimuth * .pi / 180, e = elevation * .pi / 180
        return SIMD3(Float(sin(a) * cos(e) * distance), Float(sin(e) * distance), Float(-cos(a) * cos(e) * distance))
    }

    private static func mapPoint(azimuth: Double, distance: Double) -> (Double, Double) {
        let r = min(1, 0.2 + 0.72 * log10(1 + distance) / log10(13))
        let a = azimuth * .pi / 180
        return (sin(a) * r, cos(a) * r)
    }

    func open(_ next: World) {
        guard let hub else { return }
        close()
        world = next
        loading = true
        token += 1
        let current = token
        DispatchQueue.global(qos: .userInitiated).async {
            var loaded: [(String, WorldSpot, AVAudioPCMBuffer, Double)] = []
            for spot in next.spots {
                guard let url = MediaStore.file("Sounds/\(spot.file).m4a") else { continue }
                if case .bed = spot.kind {
                    guard let pair = try? SpatialEngine.channelBuffers(url: url), !pair.isEmpty else { continue }
                    let width = 55.0
                    for (i, buffer) in pair.prefix(2).enumerated() {
                        loaded.append(("\(spot.file)-\(i)", spot, buffer, spot.azimuth + (i == 0 ? -width : width)))
                    }
                } else if let buffer = try? SpatialEngine.monoBuffer(url: url) {
                    loaded.append((spot.file, spot, buffer, spot.azimuth))
                }
            }
            DispatchQueue.main.async {
                guard current == self.token else { return }
                var next: [FieldItem] = []
                for (id, spot, buffer, azimuth) in loaded {
                    var loops = true
                    switch spot.kind {
                    case .random, .pass: loops = false
                    default: break
                    }
                    let source = hub.engine.addSource(id: id, buffer: buffer, loops: loops)
                    source.position = Self.position(azimuth: azimuth, elevation: spot.elevation, distance: spot.distance)
                    source.gain = spot.gain
                    source.reverb = spot.distance > 9 ? 0.5 : 0.2
                    if !id.hasSuffix("-1") {
                        let p = Self.mapPoint(azimuth: spot.azimuth, distance: spot.distance)
                        next.append(FieldItem(id: id, label: spot.label, x: p.0, y: p.1))
                    }
                }
                self.items = next
                self.loading = false
                self.start()
            }
        }
    }

    private func ids(_ item: FieldItem) -> [String] {
        item.id.hasSuffix("-0") ? [item.id, String(item.id.dropLast(2)) + "-1"] : [item.id]
    }

    func setMuted(_ item: FieldItem, _ muted: Bool) {
        guard let index = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[index].muted = muted
        for id in ids(item) { hub?.engine.sources[id]?.muted = muted }
    }

    func start() {
        guard let hub, let world, !playing else { return }
        hub.engine.start()
        guard hub.engine.isRunning else { return }
        playing = true
        for spot in world.spots {
            switch spot.kind {
            case .loop:
                hub.engine.play(spot.file)
            case .bed:
                hub.engine.play("\(spot.file)-0")
                hub.engine.play("\(spot.file)-1")
            case .random(let gap, let spread):
                schedule(after: Double.random(in: 2...gap.lowerBound)) { [weak self] in
                    self?.fire(spot, spread: spread, gap: gap)
                }
            case .pass(let from, let to, let gap):
                schedule(after: Double.random(in: 4...gap.lowerBound)) { [weak self] in
                    self?.pass(spot, from: from, to: to, gap: gap)
                }
            }
        }
    }

    private func schedule(after delay: Double, _ work: @escaping () -> Void) {
        let timer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { _ in work() }
        timers.append(timer)
    }

    private func fire(_ spot: WorldSpot, spread: Double, gap: ClosedRange<Double>) {
        guard playing, let hub, let source = hub.engine.sources[spot.file] else { return }
        let azimuth = spot.azimuth + Double.random(in: -spread...spread)
        source.position = Self.position(azimuth: azimuth, elevation: spot.elevation + Double.random(in: -6...6), distance: spot.distance)
        if let index = items.firstIndex(where: { $0.id == spot.file }) {
            let p = Self.mapPoint(azimuth: azimuth, distance: spot.distance)
            items[index].x = p.0
            items[index].y = p.1
        }
        hub.engine.play(spot.file)
        let length = source.buffer.map { Double($0.frameLength) / $0.format.sampleRate } ?? 3
        schedule(after: length + Double.random(in: gap)) { [weak self] in self?.fire(spot, spread: spread, gap: gap) }
    }

    private func pass(_ spot: WorldSpot, from: Double, to: Double, gap: ClosedRange<Double>) {
        guard playing, let hub, let source = hub.engine.sources[spot.file] else { return }
        let length = source.buffer.map { Double($0.frameLength) / $0.format.sampleRate } ?? 10
        let reverse = Bool.random()
        let a0 = reverse ? to : from, a1 = reverse ? from : to
        let begin = Date()
        hub.engine.play(spot.file)
        let mover = Timer.scheduledTimer(withTimeInterval: 1.0 / 30, repeats: true) { [weak self] t in
            guard let self, self.playing else {
                t.invalidate()
                return
            }
            let u = min(1, Date().timeIntervalSince(begin) / length)
            let azimuth = a0 + (a1 - a0) * u
            source.position = Self.position(azimuth: azimuth, elevation: spot.elevation, distance: spot.distance)
            if let index = self.items.firstIndex(where: { $0.id == spot.file }) {
                let p = Self.mapPoint(azimuth: azimuth, distance: spot.distance)
                self.items[index].x = p.0
                self.items[index].y = p.1
            }
            if u >= 1 { t.invalidate() }
        }
        timers.append(mover)
        schedule(after: length + Double.random(in: gap)) { [weak self] in self?.pass(spot, from: from, to: to, gap: gap) }
    }

    func stop() {
        for timer in timers { timer.invalidate() }
        timers.removeAll()
        hub?.engine.pause()
        playing = false
    }

    func close() {
        token += 1
        stop()
        hub?.engine.removeAll()
        world = nil
        items = []
    }
}

struct WorldsToy: View {
    @Environment(AppModel.self) private var app
    @State private var model = WorldsModel()

    var body: some View {
        @Bindable var model = model
        Group {
            if let world = model.world {
                VStack(spacing: 10) {
                    ZStack(alignment: .topTrailing) {
                        LiveField(items: $model.items, draggable: false)
                        if model.loading {
                            ProgressView().controlSize(.small).tint(Theme.dim).padding(14)
                        } else {
                            IconButton(symbol: "scope", size: 32) { app.hub.head.recenter() }.padding(10)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: 240, maxHeight: 420)
                    .card(22)

                    ScrollView {
                        VStack(spacing: 8) {
                            HeadNotice()
                            Button { model.close() } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(world.name).font(.ui(14.5, .semibold))
                                        Text(world.line).font(.ui(11.5)).foregroundStyle(Theme.dim)
                                    }
                                    Spacer()
                                    Text("Change").font(.ui(12)).foregroundStyle(Theme.dim)
                                }
                                .padding(.horizontal, 14)
                                .frame(height: 52)
                                .card(14)
                            }
                            .buttonStyle(PressStyle(scale: 0.98))
                            ForEach(model.items) { item in
                                Row(title: item.label, dot: !item.muted) {
                                    Switch(isOn: Binding(get: { !item.muted }, set: { model.setMuted(item, !$0) }))
                                }
                            }
                        }
                    }
                    .scrollIndicators(.hidden)

                    PrimaryButton(title: model.playing ? "Pause" : "Play") {
                        if model.playing { model.stop() } else { model.start() }
                    }
                }
                .cascade(1)
            } else {
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(Array(World.all.enumerated()), id: \.element.id) { index, world in
                            Button { model.open(world) } label: {
                                HStack(spacing: 12) {
                                    Text(String(format: "%02d", index + 1)).font(.mono(11)).foregroundStyle(Theme.faint)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(world.name).font(.ui(17, .semibold))
                                        Text(world.line).font(.ui(12.5)).foregroundStyle(Theme.dim)
                                    }
                                    Spacer(minLength: 8)
                                    Text("\(world.spots.count) sounds").font(.mono(10.5)).foregroundStyle(Theme.faint)
                                }
                                .padding(.horizontal, 16)
                                .frame(height: 72)
                                .card(18)
                            }
                            .buttonStyle(PressStyle(scale: 0.98))
                            .cascade(index)
                        }
                        Text("Close your eyes and look around. Every sound stays where it is.")
                            .font(.ui(12.5))
                            .foregroundStyle(Theme.dim)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 6)
                            .padding(.top, 4)
                    }
                }
                .scrollIndicators(.hidden)
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 12)
        .onAppear { model.setup(app.hub) }
        .onDisappear { model.close() }
    }
}
