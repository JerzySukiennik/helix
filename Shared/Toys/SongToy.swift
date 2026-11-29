// Inside the Song: a whole track played from its four stems, each a musician you can move, mute or stand next to.
import SwiftUI
import Observation

@Observable
final class SongModel {
    enum Layout: String, CaseIterable {
        case stage, circle, inside
    }

    var items: [FieldItem] = []
    var song: Song?
    var playing = false
    var position = 0.0
    var duration = 0.0
    var layout: Layout = .stage
    var scrubbing = false
    var room = 0.35
    @ObservationIgnored private weak var hub: AudioHub?
    @ObservationIgnored private var transport: StemTransport?
    @ObservationIgnored private var timer: Timer?

    static let radius: Float = 2.4
    static let spots: [Layout: [String: (Double, Double)]] = [
        .stage: ["vocals": (0, 0.6), "drums": (0.12, 0.98), "bass": (-0.62, 0.72), "other": (0.66, 0.7)],
        .circle: ["vocals": (0, 0.8), "drums": (0, -0.8), "bass": (-0.8, 0), "other": (0.8, 0)],
        .inside: ["vocals": (0, 0.3), "drums": (0.22, -0.2), "bass": (-0.28, -0.08), "other": (0.3, 0.2)]
    ]

    func setup(_ hub: AudioHub) {
        self.hub = hub
        transport = StemTransport(engine: hub.engine)
        transport?.onFinish = { [weak self] in
            self?.playing = false
            self?.position = 0
        }
        hub.engine.setRoom(room)
        timer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            guard let self, self.playing, !self.scrubbing, let transport = self.transport else { return }
            self.position = transport.position
        }
    }

    func load(_ song: Song, autoplay: Bool = true) {
        guard let transport else { return }
        self.song = song
        playing = false
        position = 0
        guard transport.load(song) else { return }
        duration = transport.duration
        let spots = Self.spots[layout] ?? [:]
        items = transport.tracks.map { track in
            let old = items.first { $0.id == track.name }
            let spot = spots[track.name] ?? (0, 0.6)
            return FieldItem(id: track.name, label: Song.stemLabels[track.name] ?? track.name, x: spot.0, y: spot.1, muted: old?.muted ?? false)
        }
        apply()
        if autoplay { toggle() }
    }

    func back() {
        transport?.unload()
        song = nil
        playing = false
        items = []
    }

    func arrange(_ next: Layout) {
        layout = next
        let spots = Self.spots[next] ?? [:]
        for i in items.indices {
            if let spot = spots[items[i].id] {
                items[i].x = spot.0
                items[i].y = spot.1
            }
        }
        apply()
    }

    func apply() {
        guard let transport else { return }
        for track in transport.tracks {
            guard let item = items.first(where: { $0.id == track.name }) else { continue }
            track.source.position = SIMD3(Float(item.x) * Self.radius, Float(item.height) * Self.radius, -Float(item.y) * Self.radius)
            track.source.muted = item.muted
        }
    }

    func toggle() {
        guard let transport else { return }
        if playing {
            transport.pause()
            position = transport.position
            playing = false
        } else {
            transport.play()
            playing = transport.isPlaying
        }
    }

    func seek(_ seconds: Double) {
        transport?.seek(to: seconds)
        position = seconds
    }

    func solo(_ id: String) {
        let only = items.allSatisfy { $0.muted == ($0.id != id) }
        for i in items.indices { items[i].muted = only ? false : items[i].id != id }
        apply()
    }

    func teardown() {
        timer?.invalidate()
        timer = nil
        transport?.unload()
        playing = false
    }
}

struct SongToy: View {
    @Environment(AppModel.self) private var app
    @State private var model = SongModel()

    var body: some View {
        @Bindable var model = model
        Group {
            if model.song == nil {
                SongList { model.load($0) }
            } else {
                VStack(spacing: 10) {
                    ZStack(alignment: .topTrailing) {
                        LiveField(items: $model.items) { model.apply() }
                        IconButton(symbol: "scope", size: 32) { app.hub.head.recenter() }.padding(10)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: 220, maxHeight: 400)
                    .card(22)

                    ScrollView {
                        VStack(spacing: 8) {
                            HeadNotice()
                            Button { model.back() } label: {
                                HStack(spacing: 10) {
                                    Cover(song: model.song, size: 26, radius: 6)
                                    Text(model.song.map { "\($0.title), \($0.artist)" } ?? "")
                                        .font(.ui(13.5, .medium))
                                        .lineLimit(1)
                                    Spacer(minLength: 8)
                                    Text("Change").font(.ui(12)).foregroundStyle(Theme.dim)
                                }
                                .padding(.horizontal, 12)
                                .frame(height: 40)
                                .card(12)
                            }
                            .buttonStyle(PressStyle(scale: 0.98))
                            Segmented(options: [(SongModel.Layout.stage, "On stage"), (.circle, "Around me"), (.inside, "In the band")],
                                      selection: Binding(get: { model.layout }, set: { model.arrange($0) }))
                            ForEach($model.items) { $item in
                                Row(title: item.label, dot: !item.muted) {
                                    Button("Solo") { model.solo(item.id) }
                                        .font(.ui(12, .semibold))
                                        .foregroundStyle(Theme.dim)
                                        .buttonStyle(.plain)
                                        .padding(.trailing, 6)
                                    Switch(isOn: Binding(get: { !item.muted }, set: { item.muted = !$0; model.apply() }))
                                }
                            }
                        }
                    }
                    .scrollIndicators(.hidden)

                    VStack(spacing: 2) {
                        ThinSlider(value: Binding(get: { model.duration > 0 ? model.position / model.duration : 0 },
                                                  set: { model.position = $0 * model.duration })) { editing in
                            if editing {
                                model.scrubbing = true
                            } else {
                                model.scrubbing = false
                                model.seek(model.position)
                            }
                        }
                        HStack {
                            Text(clock(model.position))
                            Spacer()
                            Text(clock(model.duration))
                        }
                        .font(.mono(11))
                        .foregroundStyle(Theme.dim)
                    }
                    .padding(.horizontal, 6)

                    PrimaryButton(title: model.playing ? "Pause" : "Play") { model.toggle() }
                }
                .cascade(1)
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 12)
        .onAppear { model.setup(app.hub) }
        .onDisappear { model.teardown() }
    }

    private func clock(_ seconds: Double) -> String {
        let s = Int(max(0, seconds))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

struct SongList: View {
    @Environment(AppModel.self) private var app
    let pick: (Song) -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 6) {
                if app.media.songs.isEmpty {
                    Text("No songs on this device yet")
                        .font(.ui(14))
                        .foregroundStyle(Theme.dim)
                        .padding(.top, 60)
                }
                ForEach(Array(app.media.songs.enumerated()), id: \.element.id) { index, song in
                    Button { pick(song) } label: {
                        HStack(spacing: 12) {
                            Cover(song: song, size: 46, radius: 10)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(song.title).font(.ui(15, .semibold)).lineLimit(1)
                                Text(song.artist).font(.ui(12)).foregroundStyle(Theme.dim).lineLimit(1)
                            }
                            Spacer(minLength: 8)
                            Image(systemName: "play.fill").font(.system(size: 11)).foregroundStyle(Theme.faint)
                        }
                        .padding(.horizontal, 10)
                        .frame(height: 62)
                        .card(16)
                    }
                    .buttonStyle(PressStyle(scale: 0.98))
                    .cascade(index)
                }
            }
        }
        .scrollIndicators(.hidden)
    }
}
