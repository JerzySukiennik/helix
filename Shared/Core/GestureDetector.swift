// Recognises a nod, a head shake and a sideways tilt from a stream of head poses.
import Foundation

enum HeadGesture: String {
    case nod, shake, tiltLeft, tiltRight
}

final class GestureDetector {
    var onGesture: ((HeadGesture) -> Void)?

    private enum Phase {
        case idle
        case nodDown(Double)
        case shakeSide(Double, Double)
    }

    private var phase: Phase = .idle
    private var basePitch = 0.0
    private var baseYaw = 0.0
    private var lastTime = 0.0
    private var quietUntil = 0.0
    private var tiltSince = 0.0
    private var tiltSide = 0.0
    private var tiltArmed = true
    private var primed = false

    private let degrees = Double.pi / 180

    func reset() {
        phase = .idle
        primed = false
        tiltArmed = true
        tiltSide = 0
    }

    func feed(_ s: HeadSample) {
        let t = s.time
        guard primed else {
            basePitch = s.pitch
            baseYaw = s.yaw
            lastTime = t
            primed = true
            return
        }
        let dt = max(0.001, min(0.2, t - lastTime))
        lastTime = t
        let dPitch = s.pitch - basePitch
        let dYaw = wrap(s.yaw - baseYaw)

        switch phase {
        case .idle:
            let k = 1 - exp(-dt / 0.9)
            basePitch += (s.pitch - basePitch) * k
            baseYaw = wrap(baseYaw + wrap(s.yaw - baseYaw) * k)
            guard t >= quietUntil else { break }
            if dPitch < -7 * degrees, abs(dYaw) < 7 * degrees {
                phase = .nodDown(t)
            } else if abs(dYaw) > 9 * degrees, abs(dPitch) < 8 * degrees {
                phase = .shakeSide(dYaw > 0 ? 1 : -1, t)
            }
        case .nodDown(let since):
            if abs(dYaw) > 12 * degrees || t - since > 0.9 {
                settle(s)
            } else if dPitch > -2.5 * degrees {
                fire(.nod, s, t)
            }
        case .shakeSide(let side, let since):
            if abs(dPitch) > 12 * degrees || t - since > 0.75 {
                settle(s)
            } else if dYaw * side < -6 * degrees {
                fire(.shake, s, t)
            }
        }

        let roll = s.roll
        if abs(roll) > 18 * degrees {
            let side = roll > 0 ? 1.0 : -1.0
            if side != tiltSide {
                tiltSide = side
                tiltSince = t
            } else if tiltArmed, t - tiltSince > 0.35 {
                tiltArmed = false
                onGesture?(side > 0 ? .tiltRight : .tiltLeft)
            }
        } else if abs(roll) < 9 * degrees {
            tiltSide = 0
            tiltArmed = true
        }
    }

    private func fire(_ gesture: HeadGesture, _ s: HeadSample, _ t: Double) {
        quietUntil = t + 0.7
        settle(s)
        onGesture?(gesture)
    }

    private func settle(_ s: HeadSample) {
        phase = .idle
        basePitch = s.pitch
        baseYaw = s.yaw
    }

    private func wrap(_ a: Double) -> Double {
        var x = a
        while x > .pi { x -= 2 * .pi }
        while x < -.pi { x += 2 * .pi }
        return x
    }
}
