// The Show: a directed four-minute tour. A narrator and real recordings move around the listener, scene by scene.
import SwiftUI
import AVFoundation
import Observation
#if os(iOS)
import UIKit
#endif

@Observable
final class ShowModel {
    struct Polar {
        var azimuth: Double
        var elevation: Double
        var distance: Double
    }

    var running = false
    var caption = ""
    var scene = 0
    var items: [FieldItem] = []
    var missing = false
    @ObservationIgnored private weak var hub: AudioHub?
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var transport: StemTransport?
    @ObservationIgnored private var direct: AVAudioPlayerNode?
    @ObservationIgnored private var duck: Float = 1
    @ObservationIgnored private var musicMode = 0
    static let scenes = 10

    func start(_ hub: AudioHub, songs: [Song]) {
        guard !running else { return }
        self.hub = hub
        guard MediaStore.file("Show/n01.m4a") != nil else {
            missing = true
            return
        }
        missing = false
        running = true
        hub.clearScene()
        hub.engine.setRoom(0.3)
        hub.engine.start()
        #if os(iOS)
        UIApplication.shared.isIdleTimerDisabled = true
        #endif
        task = Task { @MainActor in
            do {
                try await self.run(songs)
            } catch {}
            self.finish()
        }
    }

    func stop() {
        task?.cancel()
    }

    private func finish() {
        transport?.unload()
        transport = nil
        direct = nil
        hub?.clearScene()
        hub?.engine.setRoom(0.4)
        running = false
        caption = ""
        scene = 0
        items = []
        #if os(iOS)
        UIApplication.shared.isIdleTimerDisabled = false
        #endif
    }

    private func pause(_ seconds: Double) async throws {
        try await Task.sleep(for: .seconds(seconds))
    }

    private func animate(_ seconds: Double, _ body: (Double) -> Void) async throws {
        let begin = Date()
        while true {
            let u = min(1, Date().timeIntervalSince(begin) / max(0.01, seconds))
            body(u)
            if u >= 1 { break }
            try await Task.sleep(for: .milliseconds(33))
        }
    }

    private func place(_ id: String, _ label: String, _ p: Polar) {
        hub?.engine.sources[id]?.position = WorldsModel.position(azimuth: p.azimuth, elevation: p.elevation, distance: p.distance)
        let r = min(1, 0.16 + 0.74 * log10(1 + p.distance) / log10(13))
        let a = p.azimuth * .pi / 180
        if let index = items.firstIndex(where: { $0.id == id }) {
            items[index].x = sin(a) * r
            items[index].y = cos(a) * r
        } else {
            items.append(FieldItem(id: id, label: label, x: sin(a) * r, y: cos(a) * r))
        }
    }

    private func drop(_ id: String) {
        hub?.engine.removeSource(id)
        items.removeAll { $0.id == id }
    }

    private func mix(_ a: Polar, _ b: Polar, _ u: Double) -> Polar {
        Polar(azimuth: a.azimuth + (b.azimuth - a.azimuth) * u, elevation: a.elevation + (b.elevation - a.elevation) * u,
              distance: a.distance + (b.distance - a.distance) * u)
    }

    private func length(_ buffer: AVAudioPCMBuffer) -> Double {
        Double(buffer.frameLength) / buffer.format.sampleRate
    }

    private func inside(_ name: String) async throws {
        guard let hub, let url = MediaStore.file("Show/\(name).m4a"), let buffer = try? SpatialEngine.monoBuffer(url: url) else { return }
        hub.engine.detachDirect()
        let player = AVAudioPlayerNode()
        hub.engine.attachDirect(player, format: buffer.format)
        direct = player
        player.volume = 0.9
        player.scheduleBuffer(buffer, at: nil, options: [], completionHandler: nil)
        player.play()
        items = [FieldItem(id: "voice", label: "Voice", x: 0, y: 0)]
        try await pause(length(buffer) + 0.2)
        player.stop()
    }

    private func say(_ name: String, from: Polar, to: Polar? = nil, tail: Double = 0.25) async throws {
        guard let hub, let url = MediaStore.file("Show/\(name).m4a"), let buffer = try? SpatialEngine.monoBuffer(url: url) else { return }
        let source = hub.engine.addSource(id: "voice", buffer: buffer, loops: false)
        source.reverb = from.distance < 0.5 ? 0.05 : 0.22
        place("voice", "Voice", from)
        hub.engine.play("voice")
        let seconds = length(buffer)
        if let to {
            try await animate(seconds) { u in self.place("voice", "Voice", self.mix(from, to, u * u * (3 - 2 * u))) }
        } else {
            try await pause(seconds)
        }
        try await pause(tail)
    }

    private func sound(_ id: String, _ label: String, file: String, at p: Polar, loops: Bool, gain: Float = 1) -> Double {
        guard let hub, let url = MediaStore.file("Sounds/\(file).m4a"), let buffer = try? SpatialEngine.monoBuffer(url: url) else { return 0 }
        let source = hub.engine.addSource(id: id, buffer: buffer, loops: loops)
        source.gain = gain
        source.reverb = p.distance > 8 ? 0.5 : 0.2
        place(id, label, p)
        hub.engine.play(id)
        return length(buffer)
    }

    private func fade(_ ids: [String], to level: Float, over seconds: Double) async throws {
        guard let hub else { return }
        let from = ids.map { hub.engine.sources[$0]?.gain ?? 0 }
        try await animate(seconds) { u in
            for (i, id) in ids.enumerated() { hub.engine.sources[id]?.gain = from[i] + (level - from[i]) * Float(u) }
        }
    }

    private func applyMusic() {
        guard let transport else { return }
        transport.mono?.volume = musicMode == 1 ? 0.75 * duck : 0
        transport.stereo?.volume = musicMode == 2 ? 0.75 * duck : 0
        for track in transport.tracks { track.source.gain = musicMode == 3 ? 1.2 * duck : 0 }
    }

    private func setDuck(_ level: Float, over seconds: Double = 0.5) async throws {
        let from = duck
        try await animate(seconds) { u in
            self.duck = from + (level - from) * Float(u)
            self.applyMusic()
        }
    }

    private func set(_ index: Int, _ text: String) {
        scene = index
        withAnimation(Theme.reveal) { caption = text }
    }

    @MainActor
    private func run(_ songs: [Song]) async throws {
        guard let hub else { return }
        let front = Polar(azimuth: 0, elevation: 0, distance: 1.6)

        set(1, "Close your eyes")
        try await pause(2.2)
        try await inside("n01")
        try await pause(0.5)

        set(2, "Inside your head")
        try await inside("n02")
        try await pause(0.3)

        set(3, "Out in the room")
        hub.head.recenter()
        try await say("n03", from: Polar(azimuth: 0, elevation: 0, distance: 0.3), to: front)
        try await say("n04", from: front, tail: 0.6)

        set(4, "Close")
        try await say("n05", from: Polar(azimuth: 35, elevation: 0, distance: 1.2), to: Polar(azimuth: 88, elevation: 0, distance: 0.2), tail: 0.5)
        try await say("n06", from: Polar(azimuth: -88, elevation: 0, distance: 0.2), tail: 0.7)

        set(5, "Around you")
        try await say("n07", from: front)
        drop("voice")
        let steps = sound("steps", "Steps", file: "footsteps_wood", at: Polar(azimuth: 20, elevation: -28, distance: 2), loops: false, gain: 1.1)
        try await animate(min(15, max(6, steps))) { u in
            self.place("steps", "Steps", Polar(azimuth: 20 + 360 * u, elevation: -28, distance: 2))
        }
        drop("steps")

        set(6, "Something is flying")
        try await say("n08", from: front)
        drop("voice")
        _ = sound("bee", "Bee", file: "bee", at: Polar(azimuth: 120, elevation: 20, distance: 2.5), loops: true, gain: 0)
        try await animate(13) { u in
            let t = u * 13
            let near = 0.85 + 0.6 * sin(t * 1.3 + 1)
            self.place("bee", "Bee", Polar(azimuth: 150 * sin(t * 0.9) + 60 * sin(t * 2.3), elevation: 14 + 26 * sin(t * 1.7), distance: max(0.3, near)))
            hub.engine.sources["bee"]?.gain = Float(min(1, t / 1.5) * min(1, (13 - t) / 2))
        }
        drop("bee")

        set(7, "Above you")
        try await say("n09", from: front)
        drop("voice")
        _ = sound("roof", "Rain", file: "rain_roof", at: Polar(azimuth: 0, elevation: 82, distance: 2.4), loops: true, gain: 0)
        try await fade(["roof"], to: 1, over: 2.5)
        try await pause(2)
        let thunder = sound("thunder", "Thunder", file: "thunder_far", at: Polar(azimuth: -70, elevation: 35, distance: 11), loops: false, gain: 1.7)
        try await pause(min(9, max(5, thunder * 0.5)))
        try await fade(["roof", "thunder"], to: 0, over: 3)
        drop("roof")
        drop("thunder")

        set(8, "Somewhere else")
        _ = sound("fire", "Fire", file: "fire", at: Polar(azimuth: 0, elevation: -22, distance: 1.7), loops: true, gain: 0)
        _ = sound("night", "Crickets", file: "crickets", at: Polar(azimuth: 180, elevation: -4, distance: 8), loops: true, gain: 0)
        try await fade(["fire", "night"], to: 1, over: 3)
        try await say("n10", from: Polar(azimuth: 0, elevation: 8, distance: 1.4), tail: 0.2)
        drop("voice")
        let owl = sound("owl", "Owl", file: "owl", at: Polar(azimuth: 168, elevation: 32, distance: 9), loops: false, gain: 1.5)
        try await pause(owl + 3.5)
        try await fade(["fire", "night"], to: 0, over: 3.5)
        drop("fire")
        drop("night")
        drop("owl")

        set(9, "One speaker")
        if let song = songs.first(where: { $0.id.contains("billie-jean") }) ?? songs.first {
            let player = StemTransport(engine: hub.engine)
            if player.load(song, withMix: true) {
                transport = player
                let spots: [String: (Double, Double)] = ["vocals": (0, 0.7), "drums": (0, -0.75), "bass": (-0.8, 0), "other": (0.8, 0)]
                for track in player.tracks { track.source.position = SIMD3(0, 0, -0.4) }
                player.seek(to: min(60, player.duration * 0.25))
                musicMode = 1
                duck = 0
                applyMusic()
                player.play()
                try await setDuck(0.45, over: 1.5)
                try await say("n11", from: front)
                try await setDuck(1)
                try await pause(5)

                set(9, "Two speakers")
                try await setDuck(0.45)
                try await say("n12", from: front)
                musicMode = 2
                try await setDuck(1)
                try await pause(6)

                set(9, "Inside the song")
                try await setDuck(0.45)
                try await say("n13", from: front)
                drop("voice")
                musicMode = 3
                applyMusic()
                try await setDuck(1, over: 0.3)
                try await animate(3.5) { u in
                    let e = u * u * (3 - 2 * u)
                    for track in player.tracks {
                        let spot = spots[track.name] ?? (0, 0.6)
                        track.source.position = SIMD3(Float(spot.0 * 2.4 * e), 0, Float(-0.4 * (1 - e) - spot.1 * 2.4 * e))
                    }
                }
                self.items = Song.stemNames.map { name in
                    let spot = spots[name] ?? (0, 0.6)
                    return FieldItem(id: name, label: Song.stemLabels[name] ?? name, x: spot.0, y: spot.1)
                }
                try await pause(4)
                try await setDuck(0.5)
                try await say("n14", from: Polar(azimuth: 0, elevation: 0, distance: 0.9))
                drop("voice")
                try await setDuck(1)
                try await pause(11)
                try await setDuck(0, over: 3.5)
                player.unload()
                transport = nil
                items = []
            }
        }

        set(10, "Open your eyes")
        try await pause(0.6)
        try await say("n15", from: front, tail: 1.2)
    }
}

struct ShowView: View {
    @Environment(AppModel.self) private var app
    let wide: Bool
    @State private var model = ShowModel()

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 12) {
            if wide {
                Text("Show")
                    .font(.ui(28, .bold))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 6)
            }
            ZStack {
                if model.running {
                    LiveField(items: $model.items, draggable: false)
                } else {
                    Glyph(toy: .stage, active: app.lively && app.tab == .show).padding(60)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(minHeight: 260, maxHeight: 460)
            .card(22)
            .cascade(0)

            VStack(alignment: .leading, spacing: 8) {
                Text(model.running ? model.caption : "The Show")
                    .font(.ui(30, .bold))
                    .contentTransition(.opacity)
                Text(model.running ? "Scene \(model.scene) of \(ShowModel.scenes)" : "About four minutes. Put both AirPods in, close your eyes and sit still. A voice will guide you, in Polish.")
                    .font(model.running ? .mono(12) : .ui(14))
                    .foregroundStyle(Theme.dim)
                    .fixedSize(horizontal: false, vertical: true)
                if model.missing {
                    Text("The show's sound files are not on this device yet.").font(.ui(13)).foregroundStyle(Theme.dim)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 6)
            .cascade(1)

            if model.running {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Theme.control)
                        Capsule().fill(Theme.ink).frame(width: geo.size.width * Double(model.scene) / Double(ShowModel.scenes))
                    }
                }
                .frame(height: 3)
                .padding(.horizontal, 6)
                .animation(Theme.reveal, value: model.scene)
            } else {
                HeadNotice()
            }

            Spacer(minLength: 0)
            PrimaryButton(title: model.running ? "Stop" : "Start the show", filled: !model.running) {
                if model.running { model.stop() } else { model.start(app.hub, songs: app.media.songs) }
            }
            .cascade(2)
        }
        .padding(.horizontal, wide ? 22 : 12)
        .padding(.top, wide ? 20 : 6)
        .padding(.bottom, 12)
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity)
        .onAppear { app.wake() }
        .onDisappear { model.stop() }
    }
}
