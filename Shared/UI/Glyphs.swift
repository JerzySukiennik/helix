// Small live line drawings, one per toy, used on tiles and as idle visuals.
import SwiftUI

struct Glyph: View {
    let toy: Toy
    var active = true

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !active)) { timeline in
            Canvas { context, size in
                GlyphArt.draw(toy, context, size, timeline.date.timeIntervalSinceReferenceDate)
            }
        }
    }
}

enum GlyphArt {
    static func draw(_ toy: Toy, _ context: GraphicsContext, _ size: CGSize, _ t: Double) {
        let w = size.width, h = size.height
        let cx = w / 2, cy = h / 2
        let r = min(w, h) * 0.34
        let lw = min(2.4, max(1.3, min(w, h) / 30))
        let dr = min(7, max(2.2, r * 0.13))
        let ink = Theme.ink, acc = Theme.accent
        let style = StrokeStyle(lineWidth: lw, lineCap: .round, lineJoin: .round)

        func ring(_ x: Double, _ y: Double, _ rr: Double, _ alpha: Double = 1, _ color: Color = ink) {
            context.stroke(Path(ellipseIn: CGRect(x: x - rr, y: y - rr, width: rr * 2, height: rr * 2)), with: .color(color.opacity(alpha)), style: style)
        }
        func dot(_ x: Double, _ y: Double, _ rr: Double, _ color: Color = acc, _ alpha: Double = 1) {
            context.fill(Path(ellipseIn: CGRect(x: x - rr, y: y - rr, width: rr * 2, height: rr * 2)), with: .color(color.opacity(alpha)))
        }
        func line(_ a: Double, _ b: Double, _ c: Double, _ d: Double, _ color: Color = ink, _ alpha: Double = 1) {
            var p = Path()
            p.move(to: CGPoint(x: a, y: b))
            p.addLine(to: CGPoint(x: c, y: d))
            context.stroke(p, with: .color(color.opacity(alpha)), style: style)
        }

        switch toy {
        case .stage:
            ring(cx, cy, r, 0.3)
            ring(cx, cy, r * 0.32)
            let a = t * 0.9
            dot(cx + cos(a) * r, cy + sin(a) * r, dr)
        case .song:
            for i in 0..<4 {
                let x = cx + (Double(i) - 1.5) * r * 0.56
                let hh = r * (0.55 + 0.45 * sin(t * 2.4 + Double(i) * 1.7))
                line(x, cy + r * 0.8, x, cy + r * 0.8 - hh * 1.5, i == 1 ? acc : ink)
            }
        case .worlds:
            for k in 0..<3 {
                var p = Path()
                for i in 0...24 {
                    let x = cx - r + Double(i) / 24 * r * 2
                    let y = cy + (Double(k) - 1) * r * 0.55 + sin(Double(i) * 0.5 + t * (1.2 + Double(k) * 0.4) + Double(k)) * r * 0.16
                    if i == 0 { p.move(to: CGPoint(x: x, y: y)) } else { p.addLine(to: CGPoint(x: x, y: y)) }
                }
                context.stroke(p, with: .color((k == 0 ? acc : ink).opacity(1 - Double(k) * 0.3)), style: style)
            }
        case .compare:
            let p = (t * 0.55).truncatingRemainder(dividingBy: 3)
            let s = Int(p)
            let f = min(1, (p - Double(s)) * 2.2)
            let e = f * f * (3 - 2 * f)
            let from = [0, r * 0.55, r][s]
            let to = [r * 0.55, r, 0][s]
            let d = from + (to - from) * e
            ring(cx, cy, r * 0.3, 0.35)
            dot(cx - d, cy, dr)
            dot(cx + d, cy, dr)
            if s == 1 { dot(cx, cy - r * e, dr, acc, e) }
            if s == 2 { dot(cx, cy - r, dr, acc, 1 - e) }
        case .head:
            let a = sin(t * 1.1) * 0.9 - .pi / 2
            ring(cx, cy, r * 0.62)
            line(cx + cos(a) * r * 0.62, cy + sin(a) * r * 0.62, cx + cos(a) * r, cy + sin(a) * r, acc)
            ring(cx, cy, r, 0.18)
        case .gestures:
            let phase = (t * 0.5).truncatingRemainder(dividingBy: 2)
            let o = sin(t * 5) * r * 0.22 * max(0, pow(sin(t * 1.57), 2))
            let dx = phase < 1 ? 0 : o
            let dy = phase < 1 ? o : 0
            ring(cx + dx, cy + dy, r * 0.55)
            dot(cx + dx, cy + dy - r * 0.55, dr * 0.8)
            line(cx - r, cy + r, cx + r, cy + r, ink, 0.25)
        case .games:
            ring(cx, cy, r, 0.3)
            line(cx - r * 0.25, cy, cx + r * 0.25, cy)
            line(cx, cy - r * 0.25, cx, cy + r * 0.25)
            dot(cx + sin(t * 0.9) * r * 0.8, cy + cos(t * 1.3) * r * 0.6, dr)
        case .tilt:
            let a = sin(t * 14) * r * 0.16 * (0.5 + 0.5 * sin(t * 1.2))
            var p = Path()
            p.move(to: CGPoint(x: cx - r, y: cy))
            p.addQuadCurve(to: CGPoint(x: cx + r, y: cy), control: CGPoint(x: cx, y: cy + a * 2))
            context.stroke(p, with: .color(ink), style: style)
            dot(cx - r, cy, dr * 0.8)
            dot(cx + r, cy, dr * 0.5, ink)
        case .hearing:
            var p = Path()
            for i in 0...60 {
                let u = Double(i) / 60
                let x = cx - r + u * r * 2
                let y = cy + sin(u * u * 24) * r * 0.42
                if i == 0 { p.move(to: CGPoint(x: x, y: y)) } else { p.addLine(to: CGPoint(x: x, y: y)) }
            }
            context.stroke(p, with: .color(ink), style: style)
            let u = (t * 0.3).truncatingRemainder(dividingBy: 1)
            line(cx - r + u * r * 2, cy - r * 0.75, cx - r + u * r * 2, cy + r * 0.75, acc)
        case .mic:
            for i in 0..<7 {
                let x = cx + (Double(i) - 3) * r * 0.31
                let hh = r * (0.15 + 0.75 * abs(sin(t * 3.1 + Double(i) * 1.9) * cos(t * 1.3 + Double(i))))
                line(x, cy - hh, x, cy + hh, i == 3 ? acc : ink)
            }
        }
    }
}
