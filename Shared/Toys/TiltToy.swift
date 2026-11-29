// Tilt: a cello you play with your head. Turning picks the note, lifting your chin swells the volume, tilting adds vibrato.
import SwiftUI
import AVFoundation
import Observation

@Observable
final class TiltModel {
    enum Scale: String, CaseIterable {
        case pentatonic, minor, major

        var steps: [Int] {
            switch self {
            case .pentatonic: [0, 2, 4, 7, 9]
            case .minor: [0, 2, 3, 5, 7, 8, 10]
            case .major: [0, 2, 4, 5, 7, 9, 11]
            }
        }
    }

    final class Voice {
        let player = AVAudioPlayerNode()
        let speed = AVAudioUnitVarispeed()
        var sample = -1
        var level: Float = 0
    }

    var playing = false
    var scale: Scale = .pentatonic
    var index = 0
    var level = 0.0
    var ready = false
    var notes: [Int] = []
    @ObservationIgnored private weak var hub: AudioHub?
    @ObservationIgnored private var samples: [(midi: Int, buffer: AVAudioPCMBuffer)] = []
    @ObservationIgnored private var voices = [Voice(), Voice()]
    @ObservationIgnored private var active = 0
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var pitch = 48.0
    @ObservationIgnored private var phase = 0.0
    @ObservationIgnored var manual: (note: Double, level: Double)?

    static let files: [(String, Int)] = [("C1", 36), ("G1", 43), ("D2", 50), ("A2", 57), ("E3", 64), ("B3", 71), ("F4", 77)]
    static let names = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]

    static func name(_ midi: Int) -> String {
        "\(names[midi % 12])\(midi / 12 - 1)"
    }

    func setup(_ hub: AudioHub) {
        self.hub = hub
        rebuild()
        DispatchQueue.global(qos: .userInitiated).async {
            var loaded: [(Int, AVAudioPCMBuffer)] = []
            for (name, midi) in Self.files {
                guard let url = MediaStore.file("Cello/\(name).m4a"), let buffer = Self.loop(url) else { continue }
                loaded.append((midi, buffer))
            }
            DispatchQueue.main.async {
                self.samples = loaded.map { (midi: $0.0, buffer: $0.1) }
                guard let format = self.samples.first?.buffer.format else { return }
                for voice in self.voices {
                    hub.engine.attachChain([voice.player, voice.speed], format: format)
                    voice.player.volume = 0
                }
                self.ready = true
            }
        }
    }

    static func loop(_ url: URL) -> AVAudioPCMBuffer? {
        guard let whole = try? SpatialEngine.monoBuffer(url: url), let data = whole.floatChannelData else { return nil }
        let rate = whole.format.sampleRate
        let start = Int(rate * 0.7), length = Int(rate * 2.6), blend = Int(rate * 0.5)
        guard Int(whole.frameLength) > start + length + blend,
              let out = AVAudioPCMBuffer(pcmFormat: whole.format, frameCapacity: AVAudioFrameCount(length)), let target = out.floatChannelData else { return nil }
        out.frameLength = AVAudioFrameCount(length)
        for i in 0..<length {
            var v = data[0][start + i]
            if i < blend {
                let k = Float(i) / Float(blend)
                v = v * k + data[0][start + length + i] * (1 - k)
            }
            target[0][i] = v
        }
        return out
    }

    func rebuild() {
        var list: [Int] = []
        for octave in 0..<2 {
            for step in scale.steps { list.append(38 + octave * 12 + step) }
        }
        list.append(62)
        notes = list
        index = min(index, list.count - 1)
    }

    func toggle() {
        guard ready, let hub else { return }
        if playing {
            timer?.invalidate()
            timer = nil
            for voice in voices {
                voice.player.stop()
                voice.level = 0
                voice.sample = -1
            }
            playing = false
            level = 0
            return
        }
        hub.engine.start()
        hub.head.recenter()
        playing = true
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60, repeats: true) { [weak self] _ in self?.step() }
    }

    private func step() {
        guard let hub, !samples.isEmpty else { return }
        let head = hub.head.current
        var position: Double
        var loud: Double
        var wobble = 0.0
        if hub.head.source == .airpods {
            position = (-head.yaw * 180 / .pi / 48 + 1) / 2
            loud = (head.pitch * 180 / .pi + 22) / 40
            wobble = min(1, abs(head.roll) * 180 / .pi / 24)
        } else if let manual {
            position = manual.note
            loud = manual.level
        } else {
            position = 0.5
            loud = 0
        }
        position = min(1, max(0, position))
        loud = min(1, max(0, loud))
        let next = Int((position * Double(notes.count - 1)).rounded())
        if next != index { index = next }
        level = loud
        let target = Double(notes[index])
        pitch += (target - pitch) * 0.22
        phase += 2 * .pi * 5.4 / 60
        let sounding = pitch + sin(phase) * 0.38 * wobble

        var best = 0
        for i in samples.indices where abs(Double(samples[i].midi) - target) < abs(Double(samples[best].midi) - target) { best = i }
        if voices[active].sample != best {
            let other = 1 - active
            let voice = voices[other]
            voice.player.stop()
            voice.player.scheduleBuffer(samples[best].buffer, at: nil, options: [.loops])
            voice.player.play()
            voice.sample = best
            active = other
        }
        for (i, voice) in voices.enumerated() {
            guard voice.sample >= 0 else { continue }
            let goal: Float = i == active ? Float(loud * loud) : 0
            voice.level += (goal - voice.level) * (i == active ? 0.12 : 0.2)
            voice.player.volume = voice.level
            voice.speed.rate = Float(pow(2, (sounding - Double(samples[voice.sample].midi)) / 12))
            if i != active, voice.level < 0.002 {
                voice.player.stop()
                voice.sample = -1
            }
        }
    }

    func teardown() {
        timer?.invalidate()
        timer = nil
        for voice in voices { voice.player.stop() }
        playing = false
    }
}

struct TiltToy: View {
    @Environment(AppModel.self) private var app
    @State private var model = TiltModel()

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 10) {
            GeometryReader { geo in
                Canvas { context, size in
                    let n = model.notes.count
                    guard n > 1 else { return }
                    let c = CGPoint(x: size.width / 2, y: size.height * 0.92)
                    let r = min(size.width * 0.46, size.height * 0.78)
                    for i in 0..<n {
                        let a = (Double(i) / Double(n - 1) - 0.5) * 1.75
                        let p = CGPoint(x: c.x + sin(a) * r, y: c.y - cos(a) * r)
                        let on = i == model.index && model.playing
                        let dot = on ? 7.0 + model.level * 7 : 3.5
                        context.fill(Path(ellipseIn: CGRect(x: p.x - dot, y: p.y - dot, width: dot * 2, height: dot * 2)),
                                     with: .color(on ? Theme.accent : Theme.ink.opacity(0.35)))
                        if on {
                            var line = Path()
                            line.move(to: c)
                            line.addLine(to: p)
                            context.stroke(line, with: .color(Theme.ink.opacity(0.18)), style: StrokeStyle(lineWidth: 1))
                        }
                    }
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { g in
                            model.manual = (min(1, max(0, g.location.x / geo.size.width)), min(1, max(0, 1 - g.location.y / geo.size.height)))
                        }
                        .onEnded { _ in model.manual = (model.manual?.note ?? 0.5, 0) }
                )
            }
            .frame(maxWidth: .infinity)
            .frame(minHeight: 220, maxHeight: 360)
            .overlay(alignment: .bottom) {
                Text(model.playing && !model.notes.isEmpty ? TiltModel.name(model.notes[model.index]) : "Cello")
                    .font(.mono(34, .medium))
                    .contentTransition(.opacity)
                    .padding(.bottom, 22)
            }
            .card(22)
            .cascade(1)

            HStack(spacing: 10) {
                guide("Turn", "picks the note")
                guide("Chin up", "plays louder")
                guide("Tilt", "adds vibrato")
            }
            .cascade(2)

            Segmented(options: [(TiltModel.Scale.pentatonic, "Pentatonic"), (.minor, "Minor"), (.major, "Major")],
                      selection: Binding(get: { model.scale }, set: { model.scale = $0; model.rebuild() }))
                .cascade(3)
            HeadNotice()
            if app.hub.head.source != .airpods {
                Text("Without head tracking, drag across the fan: sideways for the note, up for volume.")
                    .font(.ui(12.5))
                    .foregroundStyle(Theme.dim)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 6)
            }
            Spacer(minLength: 0)
            PrimaryButton(title: model.playing ? "Stop" : (model.ready ? "Play" : "Loading")) { model.toggle() }
                .cascade(4)
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 12)
        .onAppear { model.setup(app.hub) }
        .onDisappear { model.teardown() }
    }

    private func guide(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.ui(13.5, .semibold))
            Text(detail).font(.ui(11.5)).foregroundStyle(Theme.dim)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
        .card(16)
    }
}
