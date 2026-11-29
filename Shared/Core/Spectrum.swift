// Turns blocks of audio samples into a row of loudness bars spaced like musical pitch.
import Foundation
import Accelerate

final class Spectrum {
    static let count = 36
    private let size = 2048
    private let log2n = vDSP_Length(11)
    private let setup: FFTSetup
    private var window: [Float]
    private var real: [Float]
    private var imag: [Float]
    private var input: [Float]
    private var smooth = [Float](repeating: 0, count: Spectrum.count)

    init() {
        setup = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2))!
        window = [Float](repeating: 0, count: size)
        vDSP_hann_window(&window, vDSP_Length(size), Int32(vDSP_HANN_NORM))
        real = [Float](repeating: 0, count: size / 2)
        imag = [Float](repeating: 0, count: size / 2)
        input = [Float](repeating: 0, count: size)
    }

    deinit {
        vDSP_destroy_fftsetup(setup)
    }

    func process(_ samples: UnsafePointer<Float>, count: Int, sampleRate: Double) -> [Float] {
        let n = min(count, size)
        for i in 0..<size { input[i] = i < n ? samples[i] * window[i] : 0 }
        var magnitudes = [Float](repeating: 0, count: size / 2)
        real.withUnsafeMutableBufferPointer { realPtr in
            imag.withUnsafeMutableBufferPointer { imagPtr in
                var split = DSPSplitComplex(realp: realPtr.baseAddress!, imagp: imagPtr.baseAddress!)
                input.withUnsafeBufferPointer { inPtr in
                    inPtr.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: size / 2) { complex in
                        vDSP_ctoz(complex, 2, &split, 1, vDSP_Length(size / 2))
                    }
                }
                vDSP_fft_zrip(setup, &split, 1, log2n, FFTDirection(FFT_FORWARD))
                vDSP_zvmags(&split, 1, &magnitudes, 1, vDSP_Length(size / 2))
            }
        }
        let low = 70.0, high = min(16000.0, sampleRate / 2 - 100)
        var out = [Float](repeating: 0, count: Self.count)
        for b in 0..<Self.count {
            let f0 = low * pow(high / low, Double(b) / Double(Self.count))
            let f1 = low * pow(high / low, Double(b + 1) / Double(Self.count))
            let i0 = max(1, Int(f0 / sampleRate * Double(size)))
            let i1 = min(size / 2 - 1, max(i0, Int(f1 / sampleRate * Double(size))))
            var peak: Float = 0
            for i in i0...i1 { peak = max(peak, magnitudes[i]) }
            let db = 10 * log10(max(peak, 1e-12)) - 20 * log10(Float(size) / 4)
            let level = max(0, min(1, (db + 78) / 60))
            smooth[b] = level > smooth[b] ? level : smooth[b] * 0.82 + level * 0.18
            out[b] = smooth[b]
        }
        return out
    }
}
