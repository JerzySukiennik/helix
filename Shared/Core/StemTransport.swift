// Plays the stems of one song from disk in sample-accurate sync, with seek and position, plus optional plain stereo and mono copies of the mix.
import Foundation
import AVFoundation

final class StemTransport {
    struct Track {
        let name: String
        let file: AVAudioFile
        let source: SpatialSource
    }

    private let engine: SpatialEngine
    private(set) var tracks: [Track] = []
    private(set) var stereo: AVAudioPlayerNode?
    private(set) var mono: AVAudioPlayerNode?
    private var mixFiles: [AVAudioFile] = []
    private(set) var isPlaying = false
    private(set) var duration = 0.0
    private var rate = 48000.0
    private var startSeconds = 0.0
    private var generation = 0
    var onFinish: (() -> Void)?

    init(engine: SpatialEngine) {
        self.engine = engine
    }

    func load(_ song: Song, withMix: Bool = false) -> Bool {
        unload()
        for name in Song.stemNames {
            guard let file = try? AVAudioFile(forReading: song.stem(name)) else { continue }
            let source = engine.addSource(id: "stem-\(name)", file: file)
            tracks.append(Track(name: name, file: file, source: source))
        }
        guard let first = tracks.first else { return false }
        rate = first.file.processingFormat.sampleRate
        duration = Double(first.file.length) / rate
        if withMix, let url = song.mix, let a = try? AVAudioFile(forReading: url), let b = try? AVAudioFile(forReading: url) {
            let s = AVAudioPlayerNode()
            let m = AVAudioPlayerNode()
            engine.attachDirect(s, format: a.processingFormat, mono: false)
            engine.attachDirect(m, format: b.processingFormat, mono: true)
            stereo = s
            mono = m
            mixFiles = [a, b]
        }
        startSeconds = 0
        return true
    }

    func unload() {
        generation += 1
        isPlaying = false
        for track in tracks { engine.removeSource(track.source.id) }
        tracks.removeAll()
        engine.detachDirect()
        stereo = nil
        mono = nil
        mixFiles.removeAll()
        duration = 0
        startSeconds = 0
    }

    var position: Double {
        guard isPlaying, let player = tracks.first?.source.player, let node = player.lastRenderTime,
              let time = player.playerTime(forNodeTime: node) else { return startSeconds }
        return min(duration, max(0, startSeconds + Double(time.sampleTime) / time.sampleRate))
    }

    func play() {
        guard !tracks.isEmpty else { return }
        engine.start()
        guard engine.isRunning else { return }
        if startSeconds >= duration - 0.05 { startSeconds = 0 }
        generation += 1
        let token = generation
        let when = AVAudioTime(hostTime: mach_absolute_time() + AVAudioTime.hostTime(forSeconds: 0.12))
        var players: [(AVAudioPlayerNode, AVAudioFile)] = tracks.map { ($0.source.player, $0.file) }
        if let stereo, let mono, mixFiles.count == 2 {
            players.append((stereo, mixFiles[0]))
            players.append((mono, mixFiles[1]))
        }
        for (index, pair) in players.enumerated() {
            let (player, file) = pair
            let fileRate = file.processingFormat.sampleRate
            let first = AVAudioFramePosition(startSeconds * fileRate)
            let count = AVAudioFrameCount(max(0, file.length - first))
            player.stop()
            guard count > 0 else { continue }
            if index == 0 {
                player.scheduleSegment(file, startingFrame: first, frameCount: count, at: nil, completionCallbackType: .dataPlayedBack) { [weak self] _ in
                    DispatchQueue.main.async {
                        guard let self, self.generation == token, self.isPlaying else { return }
                        self.isPlaying = false
                        self.startSeconds = 0
                        self.onFinish?()
                    }
                }
            } else {
                player.scheduleSegment(file, startingFrame: first, frameCount: count, at: nil)
            }
            player.play(at: when)
        }
        isPlaying = true
    }

    func pause() {
        guard isPlaying else { return }
        let now = position
        generation += 1
        isPlaying = false
        for track in tracks { track.source.player.stop() }
        stereo?.stop()
        mono?.stop()
        startSeconds = now
    }

    func seek(to seconds: Double) {
        let wasPlaying = isPlaying
        if wasPlaying {
            generation += 1
            isPlaying = false
            for track in tracks { track.source.player.stop() }
            stereo?.stop()
            mono?.stop()
        }
        startSeconds = min(max(0, seconds), max(0, duration - 0.1))
        if wasPlaying { play() }
    }
}
