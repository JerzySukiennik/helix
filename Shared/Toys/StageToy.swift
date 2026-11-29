// Stage: four looping stems of a song that can be dragged anywhere around the head, in plan view or from behind for height.
import SwiftUI
import AVFoundation
import Observation

@Observable
final class StageModel {
    var items: [FieldItem] = []
    var room = 0.42
    var playing = false
    var loading = false
    var side = false
    var worldLocked = true
    var orbit = false
    var song: Song?
    @ObservationIgnored private weak var hub: AudioHub?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var token = 0

    static let radius: Float = 2.6
    static let layout: [String: (Double, Double)] = ["vocals": (0, 0.62), "drums": (0.7, -0.25), "bass": (-0.66, -0.34), "other": (-0.5, 0.72)]

    func setup(_ hub: AudioHub, song: Song?) {
        self.hub = hub
        hub.engine.setRoom(room)
        if let song { load(song) }
    }

    func load(_ song: Song) {
        guard let hub else { return }
        self.song = song
        token += 1
        let current = token
        let wasPlaying = playing
        playing = false
        loading = true
        hub.engine.removeAll()
        let kept = items
        DispatchQueue.global(qos: .userInitiated).async {
            var buffers: [(String, AVAudioPCMBuffer)] = []
            let length = (try? AVAudioFile(forReading: song.stem("vocals")))?.length ?? 0
            let seconds = Double(length) / 48000
            let start = max(0, min(seconds - 46, seconds * 0.27))
            for name in Song.stemNames {
                if let buffer = try? SpatialEngine.monoBuffer(url: song.stem(name), from: start, duration: 44) { buffers.append((name, buffer)) }
            }
            DispatchQueue.main.async {
                guard current == self.token else { return }
                var next: [FieldItem] = []
                for (name, buffer) in buffers {
                    hub.engine.addSource(id: name, buffer: buffer)
                    let old = kept.first { $0.id == name }
                    let spot = Self.layout[name] ?? (0, 0.6)
                    next.append(FieldItem(id: name, label: Song.stemLabels[name] ?? name, x: old?.x ?? spot.0, y: old?.y ?? spot.1,
                                          height: old?.height ?? 0, muted: old?.muted ?? false))
                }
                self.items = next
                self.loading = false
                self.apply()
                if wasPlaying { self.toggle() }
            }
        }
    }

    func apply() {
        guard let hub else { return }
        for item in items {
            guard let source = hub.engine.sources[item.id] else { continue }
            source.position = SIMD3(Float(item.x) * Self.radius, Float(item.height) * Self.radius, -Float(item.y) * Self.radius)
            source.muted = item.muted
        }
    }

    func toggle() {
        guard let hub, !items.isEmpty else { return }
        if playing {
            hub.engine.pause()
            playing = false
        } else {
            hub.engine.start()
            hub.engine.play(nil, at: AVAudioTime(hostTime: mach_absolute_time() + AVAudioTime.hostTime(forSeconds: 0.1)))
            playing = hub.engine.isRunning
        }
    }

    func setOrbit(_ on: Bool) {
        orbit = on
        timer?.invalidate()
        timer = nil
        guard on else { return }
        var last = Date()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            guard let self else { return }
            let now = Date()
            let step = now.timeIntervalSince(last) * 0.5
            last = now
            for i in self.items.indices {
                let x = self.items[i].x, y = self.items[i].y
                self.items[i].x = x * cos(step) + y * sin(step)
                self.items[i].y = -x * sin(step) + y * cos(step)
            }
            self.apply()
        }
    }

    func teardown() {
        token += 1
        timer?.invalidate()
        timer = nil
        playing = false
    }
}

struct StageToy: View {
    @Environment(AppModel.self) private var app
    @State private var model = StageModel()

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 10) {
            ZStack(alignment: .topTrailing) {
                LiveField(items: $model.items, side: model.side) { model.apply() }
                if model.loading {
                    ProgressView().controlSize(.small).tint(Theme.dim).padding(14)
                } else {
                    IconButton(symbol: "scope", size: 32) { app.hub.head.recenter() }.padding(10)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(minHeight: 240, maxHeight: 420)
            .card(22)
            .cascade(1)

            ScrollView {
                VStack(spacing: 8) {
                    HeadNotice()
                    ForEach($model.items) { $item in
                        Row(title: item.label, dot: true) {
                            Switch(isOn: Binding(get: { !item.muted }, set: { item.muted = !$0; model.apply() }))
                        }
                    }
                    Segmented(options: [(false, "From above"), (true, "From behind")], selection: $model.side)
                        .padding(.top, 4)
                    Row(title: "Stays in the room") {
                        Switch(isOn: Binding(get: { model.worldLocked }, set: { model.worldLocked = $0; app.hub.setFollowsHead($0) }))
                    }
                    Row(title: "Circle around me") {
                        Switch(isOn: Binding(get: { model.orbit }, set: { model.setOrbit($0) }))
                    }
                    SliderRow(label: "Room", text: "\(Int(model.room * 100))%", value: Binding(get: { model.room }, set: { model.room = $0; app.hub.engine.setRoom($0) }))
                        .padding(.horizontal, 6)
                        .padding(.top, 4)
                    SongMenu(song: model.song) { model.load($0) }
                }
                .cascade(2)
            }
            .scrollIndicators(.hidden)

            PrimaryButton(title: model.playing ? "Pause" : "Play") { model.toggle() }
                .cascade(3)
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 12)
        .onAppear { model.setup(app.hub, song: app.media.songs.first { $0.id.contains("billie-jean") } ?? app.media.songs.first) }
        .onDisappear { model.teardown() }
    }
}

struct SongMenu: View {
    @Environment(AppModel.self) private var app
    let song: Song?
    let pick: (Song) -> Void

    var body: some View {
        Menu {
            ForEach(app.media.songs) { item in
                Button("\(item.title), \(item.artist)") { pick(item) }
            }
        } label: {
            HStack(spacing: 10) {
                Cover(song: song, size: 26, radius: 6)
                Text(song.map { "\($0.title), \($0.artist)" } ?? "No songs found")
                    .font(.ui(13.5, .medium))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.dim)
            }
            .padding(.horizontal, 12)
            .frame(height: 40)
            .card(12)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
    }
}

struct Cover: View {
    let song: Song?
    var size: CGFloat = 44
    var radius: CGFloat = 10

    var body: some View {
        Group {
            if let url = song?.cover, let image = PlatformImage(contentsOfFile: url.path) {
                #if os(iOS)
                Image(uiImage: image).resizable().scaledToFill()
                #else
                Image(nsImage: image).resizable().scaledToFill()
                #endif
            } else {
                Theme.raised
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

#if os(iOS)
typealias PlatformImage = UIImage
#else
typealias PlatformImage = NSImage
#endif
