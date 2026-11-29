// Stem trainer: plays a song and lights up each control as you press, double-press, triple-press, hold or swipe the AirPods stem.
import SwiftUI
import MediaPlayer
import AVFoundation
import Observation

@Observable
final class TrainerModel {
    enum Move: String, CaseIterable {
        case press, double, triple, hold, swipe

        var title: String {
            switch self {
            case .press: "Press once"
            case .double: "Press twice"
            case .triple: "Press three times"
            case .hold: "Press and hold"
            case .swipe: "Swipe up or down"
            }
        }

        var effect: String {
            switch self {
            case .press: "Play or pause"
            case .double: "Next track"
            case .triple: "Previous track"
            case .hold: "Switch listening mode"
            case .swipe: "Volume"
            }
        }
    }

    var counts: [Move: Int] = [:]
    var last: Move?
    var note = "Music is playing. Now use the stem of either AirPod."
    var playing = false
    var song: Song?
    @ObservationIgnored private weak var hub: AudioHub?
    @ObservationIgnored private var transport: StemTransport?
    @ObservationIgnored private var songs: [Song] = []
    @ObservationIgnored private var tokens: [(MPRemoteCommand, Any)] = []
    @ObservationIgnored private var volumeWatch: NSKeyValueObservation?
    @ObservationIgnored private var lastVolume: Float = -1
    @ObservationIgnored private var knownMode: ListeningMode?

    func setup(_ hub: AudioHub, songs: [Song], mode: ListeningMode?) {
        self.hub = hub
        self.songs = songs
        knownMode = mode
        transport = StemTransport(engine: hub.engine)
        hub.engine.setRoom(0.3)
        if let first = songs.first(where: { $0.id.contains("september") }) ?? songs.first { load(first) }
        let center = MPRemoteCommandCenter.shared()
        func bind(_ command: MPRemoteCommand, _ move: Move, _ action: @escaping () -> Void) {
            command.isEnabled = true
            let token = command.addTarget { [weak self] _ in
                DispatchQueue.main.async {
                    self?.mark(move)
                    action()
                }
                return .success
            }
            tokens.append((command, token))
        }
        bind(center.togglePlayPauseCommand, .press) { [weak self] in self?.toggle() }
        bind(center.playCommand, .press) { [weak self] in if self?.playing == false { self?.toggle() } }
        bind(center.pauseCommand, .press) { [weak self] in if self?.playing == true { self?.toggle() } }
        bind(center.nextTrackCommand, .double) { [weak self] in self?.skip(1) }
        bind(center.previousTrackCommand, .triple) { [weak self] in self?.skip(-1) }
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        lastVolume = session.outputVolume
        volumeWatch = session.observe(\.outputVolume, options: [.new]) { [weak self] _, change in
            guard let value = change.newValue else { return }
            DispatchQueue.main.async {
                guard let self, abs(value - self.lastVolume) > 0.001 else { return }
                self.lastVolume = value
                self.mark(.swipe)
                self.note = "Volume \(Int((value * 100).rounded()))%"
            }
        }
        #endif
        toggle()
    }

    func modeChanged(_ mode: ListeningMode?) {
        guard let mode, mode != knownMode else { return }
        if knownMode != nil {
            mark(.hold)
            note = "Listening mode: \(mode.label)"
        }
        knownMode = mode
    }

    private func mark(_ move: Move) {
        counts[move, default: 0] += 1
        last = move
        note = "\(move.title): \(move.effect.lowercased())"
    }

    private func load(_ next: Song) {
        guard let transport else { return }
        song = next
        guard transport.load(next) else { return }
        let spots = SongModel.spots[.stage] ?? [:]
        for track in transport.tracks {
            let spot = spots[track.name] ?? (0, 0.6)
            track.source.position = SIMD3(Float(spot.0) * 2.4, 0, -Float(spot.1) * 2.4)
        }
        publish()
    }

    private func publish() {
        guard let song else { return }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [
            MPMediaItemPropertyTitle: song.title,
            MPMediaItemPropertyArtist: song.artist,
            MPMediaItemPropertyPlaybackDuration: transport?.duration ?? 0,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: transport?.position ?? 0,
            MPNowPlayingInfoPropertyPlaybackRate: playing ? 1.0 : 0.0
        ]
        #if os(macOS)
        MPNowPlayingInfoCenter.default().playbackState = playing ? .playing : .paused
        #endif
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
        publish()
    }

    private func skip(_ step: Int) {
        guard let song, let index = songs.firstIndex(of: song), !songs.isEmpty else { return }
        let was = playing
        playing = false
        load(songs[(index + step + songs.count) % songs.count])
        if was { toggle() }
    }

    func teardown() {
        for (command, token) in tokens { command.removeTarget(token) }
        tokens.removeAll()
        volumeWatch?.invalidate()
        volumeWatch = nil
        transport?.unload()
        playing = false
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }
}

struct TrainerView: View {
    @Environment(AppModel.self) private var app
    let close: () -> Void
    @State private var model = TrainerModel()

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                IconButton(symbol: "chevron.left") { close() }
                Text("Stem trainer").font(.ui(19, .bold))
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.top, 6)
            .padding(.bottom, 10)

            VStack(spacing: 10) {
                VStack(spacing: 10) {
                    StemDrawing(tick: model.counts.values.reduce(0, +))
                        .frame(height: 150)
                    Text(model.note)
                        .font(.ui(15, .semibold))
                        .multilineTextAlignment(.center)
                        .contentTransition(.opacity)
                        .animation(Theme.quick, value: model.note)
                }
                .padding(16)
                .frame(maxWidth: .infinity)
                .card(22)

                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(TrainerModel.Move.allCases, id: \.self) { move in
                            HStack(spacing: 12) {
                                Circle()
                                    .fill((model.counts[move] ?? 0) > 0 ? Theme.accent : Theme.control)
                                    .frame(width: 8, height: 8)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(move.title).font(.ui(14, .semibold))
                                    Text(move.effect).font(.ui(11.5)).foregroundStyle(Theme.dim)
                                }
                                Spacer()
                                Text("\(model.counts[move] ?? 0)").font(.mono(15, .medium)).foregroundStyle(Theme.dim)
                            }
                            .padding(.horizontal, 14)
                            .frame(height: 52)
                            .card(14)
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
                        Text("The stem has a flat touch area. Squeeze it between two fingers for presses, and slide a finger along it for volume. What a long press does is set in Settings, under your AirPods.")
                            .font(.ui(12.5))
                            .foregroundStyle(Theme.dim)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 6)
                    }
                }
                .scrollIndicators(.hidden)

                PrimaryButton(title: model.playing ? "Pause" : "Play") { model.toggle() }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 12)
        }
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity)
        .onAppear { model.setup(app.hub, songs: app.media.songs, mode: app.pods.mode) }
        .onDisappear {
            model.teardown()
            app.hub.clearScene()
        }
        .onChange(of: app.pods.mode) { model.modeChanged(app.pods.mode) }
    }
}

struct StemDrawing: View {
    let tick: Int
    @State private var pulse = false

    var body: some View {
        Canvas { context, size in
            let cx = size.width / 2
            let top = size.height * 0.08
            let bud = CGRect(x: cx - 26, y: top, width: 52, height: 46)
            let stem = CGRect(x: cx + 2, y: top + 30, width: 15, height: size.height * 0.62)
            let line = StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round)
            context.stroke(Path(roundedRect: bud, cornerRadius: 22), with: .color(Theme.ink), style: line)
            context.stroke(Path(roundedRect: stem, cornerRadius: 7.5), with: .color(Theme.ink), style: line)
            let pad = CGRect(x: stem.minX + 3, y: stem.minY + stem.height * 0.34, width: stem.width - 6, height: stem.height * 0.36)
            context.fill(Path(roundedRect: pad, cornerRadius: 4), with: .color(pulse ? Theme.accent : Theme.control))
        }
        .onChange(of: tick) {
            withAnimation(Theme.quick) { pulse = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                withAnimation(Theme.reveal) { pulse = false }
            }
        }
    }
}
