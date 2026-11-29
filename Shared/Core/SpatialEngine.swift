// Binaural 3D audio: mono sources placed around a head-tracked listener, rendered with HRTF through AVAudioEngine.
import Foundation
import AVFoundation
import simd

final class SpatialSource {
    let id: String
    let player = AVAudioPlayerNode()
    fileprivate(set) var buffer: AVAudioPCMBuffer?
    fileprivate(set) var loops = true

    var position = SIMD3<Float>(0, 0, -1.5) {
        didSet { player.position = AVAudio3DPoint(x: position.x, y: position.y, z: position.z) }
    }
    var gain: Float = 1 {
        didSet { player.volume = muted ? 0 : gain }
    }
    var muted = false {
        didSet { player.volume = muted ? 0 : gain }
    }
    var reverb: Float = 0.25 {
        didSet { player.reverbBlend = reverb }
    }

    fileprivate init(id: String) {
        self.id = id
    }
}

final class SpatialEngine {
    let engine = AVAudioEngine()
    let environment = AVAudioEnvironmentNode()
    private(set) var sources: [String: SpatialSource] = [:]
    private(set) var lastError = ""
    private var directNodes: [AVAudioNode] = []

    var isRunning: Bool { engine.isRunning }

    init() {
        engine.attach(environment)
        environment.outputType = .headphones
        environment.distanceAttenuationParameters.distanceAttenuationModel = .inverse
        environment.distanceAttenuationParameters.referenceDistance = 1
        environment.distanceAttenuationParameters.maximumDistance = 40
        environment.distanceAttenuationParameters.rolloffFactor = 1
        environment.reverbParameters.enable = true
        environment.reverbParameters.loadFactoryReverbPreset(.mediumRoom)
        environment.reverbParameters.level = -14
        environment.listenerPosition = AVAudio3DPoint(x: 0, y: 0, z: 0)
        let rate = engine.outputNode.outputFormat(forBus: 0).sampleRate
        let stereo = AVAudioFormat(standardFormatWithSampleRate: rate > 0 ? rate : 48000, channels: 2)
        engine.connect(environment, to: engine.mainMixerNode, format: stereo)
    }

    static func activateSession() -> String {
        #if os(iOS)
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [])
            try session.setActive(true)
            return ""
        } catch {
            return error.localizedDescription
        }
        #else
        return ""
        #endif
    }

    static func monoBuffer(url: URL) throws -> AVAudioPCMBuffer {
        let file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        let frames = AVAudioFrameCount(file.length)
        guard frames > 0, let full = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else {
            throw NSError(domain: "Helix", code: 1, userInfo: [NSLocalizedDescriptionKey: "Empty audio file"])
        }
        try file.read(into: full)
        guard let mono = AVAudioFormat(standardFormatWithSampleRate: format.sampleRate, channels: 1),
              let out = AVAudioPCMBuffer(pcmFormat: mono, frameCapacity: full.frameLength),
              let source = full.floatChannelData, let target = out.floatChannelData else {
            throw NSError(domain: "Helix", code: 2, userInfo: [NSLocalizedDescriptionKey: "Unsupported audio format"])
        }
        out.frameLength = full.frameLength
        let n = Int(full.frameLength)
        let channels = Int(format.channelCount)
        let scale = 1 / Float(channels)
        for i in 0..<n {
            var sum: Float = 0
            for c in 0..<channels { sum += source[c][i] }
            target[0][i] = sum * scale
        }
        return out
    }

    @discardableResult
    func addSource(id: String, buffer: AVAudioPCMBuffer, loops: Bool = true) -> SpatialSource {
        removeSource(id)
        let source = SpatialSource(id: id)
        source.buffer = buffer
        source.loops = loops
        engine.attach(source.player)
        engine.connect(source.player, to: environment, format: buffer.format)
        source.player.renderingAlgorithm = .HRTFHQ
        source.player.sourceMode = .spatializeIfMono
        source.player.reverbBlend = source.reverb
        source.player.position = AVAudio3DPoint(x: source.position.x, y: source.position.y, z: source.position.z)
        sources[id] = source
        return source
    }

    @discardableResult
    func addSource(id: String, url: URL, loops: Bool = true) throws -> SpatialSource {
        addSource(id: id, buffer: try Self.monoBuffer(url: url), loops: loops)
    }

    @discardableResult
    func addSource(id: String, file: AVAudioFile) -> SpatialSource {
        removeSource(id)
        let source = SpatialSource(id: id)
        source.loops = false
        engine.attach(source.player)
        engine.connect(source.player, to: environment, format: file.processingFormat)
        source.player.renderingAlgorithm = .HRTFHQ
        source.player.sourceMode = file.processingFormat.channelCount > 1 ? .pointSource : .spatializeIfMono
        source.player.reverbBlend = source.reverb
        source.player.position = AVAudio3DPoint(x: source.position.x, y: source.position.y, z: source.position.z)
        sources[id] = source
        return source
    }

    func attachDirect(_ player: AVAudioNode, format: AVAudioFormat, mono: Bool = false) {
        engine.attach(player)
        if mono {
            let fold = AVAudioMixerNode()
            engine.attach(fold)
            directNodes.append(fold)
            engine.connect(player, to: fold, format: format)
            engine.connect(fold, to: engine.mainMixerNode, format: AVAudioFormat(standardFormatWithSampleRate: format.sampleRate, channels: 1))
        } else {
            engine.connect(player, to: engine.mainMixerNode, format: format)
        }
        directNodes.append(player)
    }

    func attachChain(_ nodes: [AVAudioNode], format: AVAudioFormat) {
        for node in nodes { engine.attach(node) }
        for i in nodes.indices {
            engine.connect(nodes[i], to: i + 1 < nodes.count ? nodes[i + 1] : engine.mainMixerNode, format: format)
        }
        directNodes.append(contentsOf: nodes)
    }

    func detachDirect() {
        for node in directNodes {
            (node as? AVAudioPlayerNode)?.stop()
            engine.detach(node)
        }
        directNodes.removeAll()
    }

    func setRoom(_ amount: Double) {
        environment.reverbParameters.level = Float(-40 + 34 * min(1, max(0, amount)))
    }

    static func monoBuffer(url: URL, from start: Double, duration: Double) throws -> AVAudioPCMBuffer {
        let file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        let first = AVAudioFramePosition(max(0, start) * format.sampleRate)
        let count = AVAudioFrameCount(max(0, min(Double(file.length - first), duration * format.sampleRate)))
        guard count > 0, let part = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count),
              let mono = AVAudioFormat(standardFormatWithSampleRate: format.sampleRate, channels: 1),
              let out = AVAudioPCMBuffer(pcmFormat: mono, frameCapacity: count) else {
            throw NSError(domain: "Helix", code: 3, userInfo: [NSLocalizedDescriptionKey: "Could not read audio segment"])
        }
        file.framePosition = first
        try file.read(into: part, frameCount: count)
        guard let source = part.floatChannelData, let target = out.floatChannelData else {
            throw NSError(domain: "Helix", code: 2, userInfo: [NSLocalizedDescriptionKey: "Unsupported audio format"])
        }
        out.frameLength = part.frameLength
        let n = Int(part.frameLength)
        let channels = Int(format.channelCount)
        let scale = 1 / Float(channels)
        let fade = min(n / 2, Int(format.sampleRate * 0.02))
        for i in 0..<n {
            var sum: Float = 0
            for c in 0..<channels { sum += source[c][i] }
            var v = sum * scale
            if i < fade { v *= Float(i) / Float(fade) }
            if i >= n - fade { v *= Float(n - 1 - i) / Float(fade) }
            target[0][i] = v
        }
        return out
    }

    static func channelBuffers(url: URL) throws -> [AVAudioPCMBuffer] {
        let file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        let frames = AVAudioFrameCount(file.length)
        guard frames > 0, let full = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
              let mono = AVAudioFormat(standardFormatWithSampleRate: format.sampleRate, channels: 1) else {
            throw NSError(domain: "Helix", code: 1, userInfo: [NSLocalizedDescriptionKey: "Empty audio file"])
        }
        try file.read(into: full)
        guard let source = full.floatChannelData else { return [] }
        var out: [AVAudioPCMBuffer] = []
        let n = Int(full.frameLength)
        let fade = min(n / 2, Int(format.sampleRate * 0.03))
        for c in 0..<Int(format.channelCount) {
            guard let buffer = AVAudioPCMBuffer(pcmFormat: mono, frameCapacity: full.frameLength), let target = buffer.floatChannelData else { continue }
            buffer.frameLength = full.frameLength
            for i in 0..<n {
                var v = source[c][i]
                if i < fade { v *= Float(i) / Float(fade) }
                if i >= n - fade { v *= Float(n - 1 - i) / Float(fade) }
                target[0][i] = v
            }
            out.append(buffer)
        }
        return out
    }

    func removeSource(_ id: String) {
        guard let source = sources.removeValue(forKey: id) else { return }
        source.player.stop()
        engine.detach(source.player)
    }

    func removeAll() {
        for id in Array(sources.keys) { removeSource(id) }
    }

    func start() {
        guard !engine.isRunning else { return }
        do {
            engine.prepare()
            try engine.start()
            lastError = ""
        } catch {
            lastError = error.localizedDescription
        }
    }

    func stop() {
        for source in sources.values { source.player.stop() }
        engine.stop()
    }

    func play(_ id: String? = nil, at time: AVAudioTime? = nil) {
        start()
        guard engine.isRunning else { return }
        let list = id.flatMap { sources[$0] }.map { [$0] } ?? Array(sources.values)
        for source in list {
            guard let buffer = source.buffer else { continue }
            source.player.stop()
            source.player.scheduleBuffer(buffer, at: nil, options: source.loops ? [.loops] : [])
            source.player.play(at: time)
        }
    }

    func pause(_ id: String? = nil) {
        let list = id.flatMap { sources[$0] }.map { [$0] } ?? Array(sources.values)
        for source in list { source.player.stop() }
    }

    func setListener(forward f: SIMD3<Double>, up u: SIMD3<Double>) {
        environment.listenerVectorOrientation = AVAudio3DVectorOrientation(
            forward: AVAudio3DVector(x: Float(f.x), y: Float(f.z), z: Float(-f.y)),
            up: AVAudio3DVector(x: Float(u.x), y: Float(u.z), z: Float(-u.y)))
    }

    func resetListener() {
        environment.listenerVectorOrientation = AVAudio3DVectorOrientation(
            forward: AVAudio3DVector(x: 0, y: 0, z: -1), up: AVAudio3DVector(x: 0, y: 1, z: 0))
    }
}
