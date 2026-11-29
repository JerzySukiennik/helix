// A clean sine generator with separate left and right levels, smooth frequency glides and an optional pulse, for the hearing checks.
import Foundation
import AVFoundation

final class ToneNode {
    struct Params {
        var frequency = 440.0
        var left: Float = 0
        var right: Float = 0
        var pulse = 0.0
    }

    private struct Render {
        var frequency = 440.0
        var phase = 0.0
        var left: Float = 0
        var right: Float = 0
        var pulsePhase = 0.0
    }

    let node: AVAudioSourceNode
    let format: AVAudioFormat
    private let params: UnsafeMutablePointer<Params>
    private let render: UnsafeMutablePointer<Render>

    init(sampleRate: Double = 48000) {
        let stereo = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2)!
        format = stereo
        let p = UnsafeMutablePointer<Params>.allocate(capacity: 1)
        p.initialize(to: Params())
        let r = UnsafeMutablePointer<Render>.allocate(capacity: 1)
        r.initialize(to: Render())
        params = p
        render = r
        node = AVAudioSourceNode(format: stereo) { _, _, frameCount, bufferList -> OSStatus in
            let buffers = UnsafeMutableAudioBufferListPointer(bufferList)
            guard let rawLeft = buffers[0].mData else { return noErr }
            let left = rawLeft.assumingMemoryBound(to: Float.self)
            let right = buffers.count > 1 ? buffers[1].mData?.assumingMemoryBound(to: Float.self) : nil
            let target = p.pointee
            var s = r.pointee
            let twoPi = 2 * Double.pi
            for i in 0..<Int(frameCount) {
                s.frequency += (target.frequency - s.frequency) * 0.003
                s.phase += twoPi * s.frequency / sampleRate
                if s.phase > twoPi { s.phase -= twoPi }
                var gate: Float = 1
                if target.pulse > 0 {
                    s.pulsePhase += target.pulse / sampleRate
                    if s.pulsePhase > 1 { s.pulsePhase -= 1 }
                    gate = Float(max(0, sin(twoPi * s.pulsePhase)))
                    gate = min(1, gate * 3)
                }
                s.left += (target.left - s.left) * 0.002
                s.right += (target.right - s.right) * 0.002
                let v = Float(sin(s.phase)) * gate
                left[i] = v * s.left
                right?[i] = v * s.right
            }
            r.pointee = s
            return noErr
        }
    }

    deinit {
        params.deallocate()
        render.deallocate()
    }

    func set(frequency: Double? = nil, left: Float? = nil, right: Float? = nil, pulse: Double? = nil) {
        if let frequency { params.pointee.frequency = frequency }
        if let left { params.pointee.left = left }
        if let right { params.pointee.right = right }
        if let pulse { params.pointee.pulse = pulse }
    }

    func silence() {
        params.pointee.left = 0
        params.pointee.right = 0
    }
}
