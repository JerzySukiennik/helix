// Gestures: recognises a nod, a shake and a tilt, and lets them control a playing song hands-free.
import SwiftUI
import Observation

@Observable
final class GesturesModel {
    var counts: [HeadGesture: Int] = [:]
    var last: HeadGesture?
    var flash = 0
    var control = true
    var playing = false
    var song: Song?
    var action = "Try a nod"
    @ObservationIgnored private weak var hub: AudioHub?
    @ObservationIgnored private var transport: StemTransport?
    @ObservationIgnored private var songs: [Song] = []

    func setup(_ hub: AudioHub, songs: [Song]) {
        self.hub = hub
        self.songs = songs
        transport = StemTransport(engine: hub.engine)
        hub.engine.setRoom(0.35)
        hub.onGesture = { [weak self] gesture in self?.handle(gesture) }
        if let first = songs.first(where: { $0.id.contains("stayin") }) ?? songs.first { load(first, play: false) }
    }

    private func load(_ next: Song, play: Bool) {
        guard let transport else { return }
        song = next
        playing = false
        guard transport.load(next) else { return }
        let spots = SongModel.spots[.stage] ?? [:]
        for track in transport.tracks {
            let spot = spots[track.name] ?? (0, 0.6)
            track.source.position = SIMD3(Float(spot.0) * 2.4, 0, -Float(spot.1) * 2.4)
        }
        if play { toggle() }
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

    private func handle(_ gesture: HeadGesture) {
        counts[gesture, default: 0] += 1
        last = gesture
        flash += 1
        guard control else {
            action = gesture.title
            return
        }
        switch gesture {
        case .nod:
            toggle()
            action = playing ? "Nod: play" : "Nod: pause"
        case .shake:
            guard let song, let index = songs.firstIndex(of: song), !songs.isEmpty else { return }
            load(songs[(index + 1) % songs.count], play: true)
            action = "Shake: next song"
        case .tiltLeft:
            transport?.seek(to: max(0, (transport?.position ?? 0) - 15))
            action = "Tilt left: back 15 s"
        case .tiltRight:
            transport?.seek(to: (transport?.position ?? 0) + 15)
            action = "Tilt right: forward 15 s"
        }
    }

    func teardown() {
        transport?.unload()
        playing = false
    }
}

extension HeadGesture {
    var title: String {
        switch self {
        case .nod: "Nod"
        case .shake: "Shake"
        case .tiltLeft: "Tilt left"
        case .tiltRight: "Tilt right"
        }
    }

    var symbol: String {
        switch self {
        case .nod: "arrow.up.and.down"
        case .shake: "arrow.left.and.right"
        case .tiltLeft: "arrow.counterclockwise"
        case .tiltRight: "arrow.clockwise"
        }
    }

    var hint: String {
        switch self {
        case .nod: "Play or pause"
        case .shake: "Next song"
        case .tiltLeft: "Back 15 seconds"
        case .tiltRight: "Forward 15 seconds"
        }
    }
}

struct GesturesToy: View {
    @Environment(AppModel.self) private var app
    @State private var model = GesturesModel()
    @State private var pulse = false

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 10) {
            VStack(spacing: 14) {
                Image(systemName: model.last?.symbol ?? "circle.dotted")
                    .font(.system(size: 54, weight: .light))
                    .foregroundStyle(pulse ? Theme.accent : Theme.ink)
                    .scaleEffect(pulse ? 1.18 : 1)
                    .frame(height: 70)
                Text(model.action)
                    .font(.ui(20, .bold))
                    .contentTransition(.opacity)
            }
            .frame(maxWidth: .infinity)
            .frame(minHeight: 190, maxHeight: 300)
            .card(22)
            .cascade(1)
            .onChange(of: model.flash) {
                withAnimation(Theme.quick) { pulse = true }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                    withAnimation(Theme.reveal) { pulse = false }
                }
            }

            ScrollView {
                VStack(spacing: 8) {
                    HeadNotice()
                    ForEach([HeadGesture.nod, .shake, .tiltLeft, .tiltRight], id: \.self) { gesture in
                        HStack(spacing: 12) {
                            Image(systemName: gesture.symbol)
                                .font(.system(size: 15, weight: .medium))
                                .frame(width: 24)
                                .foregroundStyle(model.last == gesture ? Theme.accent : Theme.ink)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(gesture.title).font(.ui(14, .semibold))
                                Text(gesture.hint).font(.ui(11.5)).foregroundStyle(Theme.dim)
                            }
                            Spacer()
                            Text("\(model.counts[gesture] ?? 0)").font(.mono(15, .medium)).foregroundStyle(Theme.dim)
                        }
                        .padding(.horizontal, 14)
                        .frame(height: 52)
                        .card(14)
                    }
                    Row(title: "Gestures control the music") {
                        Switch(isOn: $model.control)
                    }
                    if let song = model.song {
                        HStack(spacing: 10) {
                            Cover(song: song, size: 26, radius: 6)
                            Text("\(song.title), \(song.artist)").font(.ui(13.5, .medium)).lineLimit(1)
                            Spacer()
                        }
                        .padding(.horizontal, 12)
                        .frame(height: 40)
                        .card(12)
                    }
                }
                .cascade(2)
            }
            .scrollIndicators(.hidden)

            PrimaryButton(title: model.playing ? "Pause" : "Play") { model.toggle() }.cascade(3)
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 12)
        .onAppear { model.setup(app.hub, songs: app.media.songs) }
        .onDisappear { model.teardown() }
    }
}
