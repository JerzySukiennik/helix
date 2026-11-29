// Mono Stereo Spatial: the same song switched instantly between one point in the head, two ears, and a room around you.
import SwiftUI
import Observation

@Observable
final class CompareModel {
    enum Mode: String, CaseIterable {
        case mono, stereo, spatial
    }

    var mode: Mode = .stereo
    var playing = false
    var song: Song?
    var items: [FieldItem] = []
    @ObservationIgnored private weak var hub: AudioHub?
    @ObservationIgnored private var transport: StemTransport?

    func setup(_ hub: AudioHub, song: Song?) {
        self.hub = hub
        transport = StemTransport(engine: hub.engine)
        transport?.onFinish = { [weak self] in self?.playing = false }
        hub.engine.setRoom(0.4)
        if let song { load(song) }
    }

    func load(_ song: Song) {
        guard let transport else { return }
        let was = playing
        playing = false
        self.song = song
        guard transport.load(song, withMix: true) else { return }
        let spots = SongModel.spots[.stage] ?? [:]
        for track in transport.tracks {
            let spot = spots[track.name] ?? (0, 0.6)
            track.source.position = SIMD3(Float(spot.0) * 2.4, 0, -Float(spot.1) * 2.4)
        }
        set(mode)
        if was { toggle() }
    }

    func set(_ next: Mode) {
        mode = next
        guard let transport, let hub else { return }
        let hasMix = transport.stereo != nil
        transport.mono?.volume = next == .mono ? 0.8 : 0
        transport.stereo?.volume = next == .stereo ? 0.8 : 0
        let spatial = next == .spatial || !hasMix
        for track in transport.tracks { track.source.gain = spatial ? 1.25 : 0 }
        hub.setFollowsHead(next == .spatial)
        let spots = SongModel.spots[.stage] ?? [:]
        switch next {
        case .mono:
            items = [FieldItem(id: "mono", label: "Everything", x: 0, y: 0)]
        case .stereo:
            items = [FieldItem(id: "l", label: "Left", x: -0.16, y: 0), FieldItem(id: "r", label: "Right", x: 0.16, y: 0)]
        case .spatial:
            items = Song.stemNames.map { name in
                let spot = spots[name] ?? (0, 0.6)
                return FieldItem(id: name, label: Song.stemLabels[name] ?? name, x: spot.0, y: spot.1)
            }
        }
    }

    func toggle() {
        guard let transport else { return }
        if playing {
            transport.pause()
            playing = false
        } else {
            transport.play()
            playing = transport.isPlaying
        }
    }

    func teardown() {
        transport?.unload()
        playing = false
    }
}

struct CompareToy: View {
    @Environment(AppModel.self) private var app
    @State private var model = CompareModel()

    private var caption: String {
        switch model.mode {
        case .mono: "One signal, identical in both ears. It sits in the middle of your head."
        case .stereo: "Two channels, left and right. Wider, but still inside your head and it turns with you."
        case .spatial: "Every instrument has a place in the room. Turn your head and the band stays where it is."
        }
    }

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 10) {
            ZStack(alignment: .topTrailing) {
                LiveField(items: $model.items, draggable: false)
                    .animation(Theme.reveal, value: model.mode)
                if model.mode == .spatial {
                    IconButton(symbol: "scope", size: 32) { app.hub.head.recenter() }.padding(10)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(minHeight: 240, maxHeight: 420)
            .card(22)
            .cascade(1)

            Segmented(options: [(CompareModel.Mode.mono, "Mono"), (.stereo, "Stereo"), (.spatial, "Spatial")],
                      selection: Binding(get: { model.mode }, set: { model.set($0) }))
                .cascade(2)

            Text(caption)
                .font(.ui(14))
                .foregroundStyle(Theme.dim)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, minHeight: 56, alignment: .topLeading)
                .padding(.horizontal, 6)
                .contentTransition(.opacity)
                .animation(Theme.quick, value: model.mode)
                .cascade(3)

            if model.mode == .spatial { HeadNotice() }
            Spacer(minLength: 0)
            SongMenu(song: model.song) { model.load($0) }.cascade(4)
            PrimaryButton(title: model.playing ? "Pause" : "Play") { model.toggle() }.cascade(5)
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 12)
        .onAppear { model.setup(app.hub, song: app.media.songs.first { $0.id.contains("get-lucky") } ?? app.media.songs.first) }
        .onDisappear { model.teardown() }
    }
}
