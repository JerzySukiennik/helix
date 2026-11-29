// Microphone: records the same sentence through the AirPods and through the device, shows a live spectrum, and plays both back.
import SwiftUI
import AVFoundation
import Observation

@Observable
final class MicModel {
    enum Source: String, CaseIterable {
        case airpods, device

        var title: String {
            switch self {
            case .airpods: "AirPods"
            case .device: MicPlatform.deviceName
            }
        }
    }

    var bands = [Float](repeating: 0, count: Spectrum.count)
    var recording: Source?
    var playing: Source?
    var progress = 0.0
    var info: [Source: String] = [:]
    var message = "Record the same sentence twice, once with each microphone, then compare."
    @ObservationIgnored private weak var hub: AudioHub?
    @ObservationIgnored private var engine: AVAudioEngine?
    @ObservationIgnored private var file: AVAudioFile?
    @ObservationIgnored private var player: AVAudioPlayer?
    @ObservationIgnored private let spectrum = Spectrum()
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var lastDraw = 0.0
    static let length = 6.0

    func url(_ source: Source) -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("helix-mic-\(source.rawValue).caf")
    }

    func has(_ source: Source) -> Bool {
        info[source] != nil && FileManager.default.fileExists(atPath: url(source).path)
    }

    func setup(_ hub: AudioHub) {
        self.hub = hub
        hub.engine.stop()
    }

    func record(_ source: Source) {
        guard recording == nil else { return }
        stopPlayback()
        MicPlatform.requestAccess { [weak self] granted in
            guard let self else { return }
            guard granted else {
                self.message = "Microphone access is off. Allow it for Helix in Settings."
                return
            }
            self.recording = source
            self.progress = 0
            MicPlatform.prepare(source) { error, label in
                if let error {
                    self.message = error
                    self.recording = nil
                    MicPlatform.restore()
                    return
                }
                self.begin(source, label: label)
            }
        }
    }

    private func begin(_ source: Source, label: String) {
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            message = "No microphone signal on this route."
            recording = nil
            MicPlatform.restore()
            return
        }
        try? FileManager.default.removeItem(at: url(source))
        file = try? AVAudioFile(forWriting: url(source), settings: format.settings)
        let rate = format.sampleRate
        input.installTap(onBus: 0, bufferSize: 2048, format: format) { [weak self] buffer, _ in
            guard let self else { return }
            try? self.file?.write(from: buffer)
            guard let data = buffer.floatChannelData else { return }
            let now = ProcessInfo.processInfo.systemUptime
            guard now - self.lastDraw > 1.0 / 30 else { return }
            self.lastDraw = now
            let bars = self.spectrum.process(data[0], count: Int(buffer.frameLength), sampleRate: rate)
            DispatchQueue.main.async { self.bands = bars }
        }
        do {
            try engine.start()
        } catch {
            message = "Could not start recording: \(error.localizedDescription)"
            recording = nil
            MicPlatform.restore()
            return
        }
        self.engine = engine
        info[source] = String(format: "%@, %.0f kHz", label, rate / 1000)
        message = "Recording through \(source.title). Speak now."
        let started = Date()
        timer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] t in
            guard let self else { return }
            self.progress = min(1, Date().timeIntervalSince(started) / Self.length)
            if self.progress >= 1 {
                t.invalidate()
                self.finish()
            }
        }
    }

    private func finish() {
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
        file = nil
        recording = nil
        bands = [Float](repeating: 0, count: Spectrum.count)
        MicPlatform.restore()
        message = has(.airpods) && has(.device) ? "Both takes are ready. Play them one after another." : "Now record the other microphone."
    }

    func play(_ source: Source) {
        guard recording == nil, has(source) else { return }
        if playing == source {
            stopPlayback()
            return
        }
        stopPlayback()
        MicPlatform.restore()
        player = try? AVAudioPlayer(contentsOf: url(source))
        player?.play()
        playing = source
        let length = player?.duration ?? Self.length
        DispatchQueue.main.asyncAfter(deadline: .now() + length + 0.1) { [weak self] in
            if self?.playing == source { self?.playing = nil }
        }
    }

    private func stopPlayback() {
        player?.stop()
        player = nil
        playing = nil
    }

    func teardown() {
        timer?.invalidate()
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
        file = nil
        stopPlayback()
        recording = nil
        MicPlatform.restore()
        hub?.engine.start()
    }
}

enum MicPlatform {
    #if os(iOS)
    static let deviceName = "iPhone"

    static func requestAccess(_ done: @escaping (Bool) -> Void) {
        AVAudioApplication.requestRecordPermission { granted in
            DispatchQueue.main.async { done(granted) }
        }
    }

    static func prepare(_ source: MicModel.Source, done: @escaping (String?, String) -> Void) {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playAndRecord, mode: .default, options: source == .airpods ? [.allowBluetoothHFP] : [.allowBluetoothA2DP])
            try session.setActive(true)
            let wanted: AVAudioSession.Port = source == .airpods ? .bluetoothHFP : .builtInMic
            guard let port = session.availableInputs?.first(where: { $0.portType == wanted }) else {
                done(source == .airpods ? "AirPods are not connected to this iPhone." : "The iPhone microphone is not available.", "")
                return
            }
            try session.setPreferredInput(port)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
                let name = session.currentRoute.inputs.first?.portName ?? port.portName
                done(nil, name)
            }
        } catch {
            done("Could not switch microphone: \(error.localizedDescription)", "")
        }
    }

    static func restore() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [])
        try? session.setActive(true)
    }
    #else
    static let deviceName = "Mac"
    private static var previous: UInt32?

    static func requestAccess(_ done: @escaping (Bool) -> Void) {
        AVCaptureDevice.requestAccess(for: .audio) { granted in
            DispatchQueue.main.async { done(granted) }
        }
    }

    static func prepare(_ source: MicModel.Source, done: @escaping (String?, String) -> Void) {
        let inputs = MacAudio.inputs()
        let match = inputs.first { source == .airpods ? $0.bluetooth : $0.builtIn }
        guard let match else {
            done(source == .airpods ? "AirPods are not connected to this Mac." : "The built-in microphone was not found.", "")
            return
        }
        if previous == nil { previous = MacAudio.defaultInput() }
        MacAudio.setDefaultInput(match.id)
        DispatchQueue.main.asyncAfter(deadline: .now() + (source == .airpods ? 1.6 : 0.5)) {
            done(nil, match.name)
        }
    }

    static func restore() {
        if let previous {
            MacAudio.setDefaultInput(previous)
            self.previous = nil
        }
    }
    #endif
}

struct MicToy: View {
    @Environment(AppModel.self) private var app
    @State private var model = MicModel()

    var body: some View {
        VStack(spacing: 10) {
            Canvas { context, size in
                let n = model.bands.count
                let gap = 3.0
                let w = (size.width - gap * Double(n - 1)) / Double(n)
                for (i, level) in model.bands.enumerated() {
                    let h = max(2, Double(level) * size.height)
                    let rect = CGRect(x: Double(i) * (w + gap), y: (size.height - h) / 2, width: w, height: h)
                    context.fill(Path(roundedRect: rect, cornerRadius: w / 2), with: .color(model.recording == nil ? Theme.faint : Theme.ink))
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity)
            .frame(minHeight: 170, maxHeight: 280)
            .card(22)
            .overlay(alignment: .bottom) {
                if model.recording != nil {
                    GeometryReader { geo in
                        Capsule().fill(Theme.accent).frame(width: geo.size.width * model.progress, height: 3)
                    }
                    .frame(height: 3)
                    .padding(.horizontal, 18)
                    .padding(.bottom, 12)
                }
            }
            .cascade(1)

            Text(model.message)
                .font(.ui(14))
                .foregroundStyle(Theme.dim)
                .frame(maxWidth: .infinity, minHeight: 40, alignment: .topLeading)
                .padding(.horizontal, 6)
                .cascade(2)

            VStack(spacing: 8) {
                ForEach(MicModel.Source.allCases, id: \.self) { source in
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(source.title).font(.ui(14.5, .semibold))
                            Text(model.info[source] ?? "not recorded yet").font(.ui(11.5)).foregroundStyle(Theme.dim).lineLimit(1)
                        }
                        Spacer(minLength: 6)
                        if model.has(source) {
                            Button { model.play(source) } label: {
                                Image(systemName: model.playing == source ? "stop.fill" : "play.fill")
                                    .font(.system(size: 13))
                                    .frame(width: 44, height: 34)
                                    .background(Theme.raised, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                            .buttonStyle(PressStyle())
                        }
                        Button { model.record(source) } label: {
                            Text(model.recording == source ? "Recording" : "Record")
                                .font(.ui(13, .semibold))
                                .foregroundStyle(model.recording == source ? Color.black : Theme.ink)
                                .frame(width: 92, height: 34)
                                .background(model.recording == source ? Theme.accent : Theme.raised, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        .buttonStyle(PressStyle())
                        .disabled(model.recording != nil)
                    }
                    .padding(.horizontal, 14)
                    .frame(height: 58)
                    .card(16)
                }
            }
            .cascade(3)

            Text("While their microphone is on, AirPods switch to a phone-call link with narrower sound. That is why music gets worse during calls, and why the two takes differ.")
                .font(.ui(12.5))
                .foregroundStyle(Theme.dim)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 6)
                .cascade(4)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 12)
        .onAppear { model.setup(app.hub) }
        .onDisappear { model.teardown() }
    }
}
