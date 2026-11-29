// Top-down (or from-behind) map of the listener's head and the sounds around it; sources can be dragged with a finger.
import SwiftUI

struct FieldItem: Identifiable, Equatable {
    let id: String
    var label: String
    var x: Double
    var y: Double
    var height = 0.0
    var muted = false
}

struct SoundField: View {
    @Binding var items: [FieldItem]
    var yaw = 0.0
    var side = false
    var draggable = true
    var onChange: (() -> Void)?
    @State private var dragging: String?

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let radius = min(size.width, size.height) * 0.42
            Canvas { context, _ in
                draw(context, center, radius)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { g in
                        guard draggable else { return }
                        if dragging == nil {
                            var best: String?
                            var distance = 36.0
                            for item in items {
                                let p = point(item, center, radius)
                                let d = hypot(p.x - g.startLocation.x, p.y - g.startLocation.y)
                                if d < distance {
                                    distance = d
                                    best = item.id
                                }
                            }
                            dragging = best
                        }
                        guard let id = dragging, let index = items.firstIndex(where: { $0.id == id }) else { return }
                        var nx = (g.location.x - center.x) / radius
                        var ny = (center.y - g.location.y) / radius
                        if side {
                            items[index].x = min(1.08, max(-1.08, nx))
                            items[index].height = min(1.0, max(-0.6, ny))
                        } else {
                            let m = hypot(nx, ny)
                            if m > 1.08 {
                                nx *= 1.08 / m
                                ny *= 1.08 / m
                            }
                            items[index].x = nx
                            items[index].y = ny
                        }
                        onChange?()
                    }
                    .onEnded { _ in dragging = nil }
            )
        }
    }

    private func point(_ item: FieldItem, _ center: CGPoint, _ radius: Double) -> CGPoint {
        CGPoint(x: center.x + item.x * radius, y: center.y - (side ? item.height : item.y) * radius)
    }

    private func draw(_ context: GraphicsContext, _ c: CGPoint, _ r: Double) {
        let hair = StrokeStyle(lineWidth: 1)
        if side {
            for k in [-0.5, 0.0, 0.5, 1.0] {
                var p = Path()
                p.move(to: CGPoint(x: c.x - r * 1.1, y: c.y - k * r))
                p.addLine(to: CGPoint(x: c.x + r * 1.1, y: c.y - k * r))
                context.stroke(p, with: .color(Theme.ink.opacity(k == 0 ? 0.2 : 0.08)), style: hair)
            }
        } else {
            for (k, alpha) in [(1.0, 0.22), (0.66, 0.14), (0.33, 0.1)] {
                context.stroke(Path(ellipseIn: CGRect(x: c.x - r * k, y: c.y - r * k, width: r * k * 2, height: r * k * 2)),
                               with: .color(Theme.ink.opacity(alpha)), style: hair)
            }
            var cross = Path()
            cross.move(to: CGPoint(x: c.x - r, y: c.y))
            cross.addLine(to: CGPoint(x: c.x + r, y: c.y))
            cross.move(to: CGPoint(x: c.x, y: c.y - r))
            cross.addLine(to: CGPoint(x: c.x, y: c.y + r))
            context.stroke(cross, with: .color(Theme.ink.opacity(0.1)), style: hair)
        }

        let head = StrokeStyle(lineWidth: 1.6, lineCap: .round)
        context.stroke(Path(ellipseIn: CGRect(x: c.x - 13, y: c.y - 13, width: 26, height: 26)), with: .color(Theme.ink), style: head)
        if side {
            for s in [-1.0, 1.0] {
                context.fill(Path(ellipseIn: CGRect(x: c.x + s * 15 - 2.6, y: c.y - 2.6, width: 5.2, height: 5.2)), with: .color(Theme.ink))
            }
        } else {
            let nx = -sin(yaw), ny = -cos(yaw)
            var nose = Path()
            nose.move(to: CGPoint(x: c.x + nx * 13, y: c.y + ny * 13))
            nose.addLine(to: CGPoint(x: c.x + nx * 21, y: c.y + ny * 21))
            context.stroke(nose, with: .color(Theme.ink), style: head)
            for s in [-1.0, 1.0] {
                let ex = c.x + (-ny) * s * 15, ey = c.y + nx * s * 15
                context.fill(Path(ellipseIn: CGRect(x: ex - 2.6, y: ey - 2.6, width: 5.2, height: 5.2)), with: .color(Theme.ink))
            }
        }

        for item in items {
            let p = point(item, c, r)
            let active = item.id == dragging
            let dotRadius = active ? 9.0 : 6.5
            let dot = Path(ellipseIn: CGRect(x: p.x - dotRadius, y: p.y - dotRadius, width: dotRadius * 2, height: dotRadius * 2))
            if item.muted {
                context.stroke(dot, with: .color(Theme.faint), style: StrokeStyle(lineWidth: 1.5))
            } else {
                context.fill(dot, with: .color(Theme.accent))
            }
            if active {
                context.stroke(Path(ellipseIn: CGRect(x: p.x - 16, y: p.y - 16, width: 32, height: 32)), with: .color(Theme.accent.opacity(0.4)), style: hair)
            }
            let below = (side ? item.height : item.y) > -0.75
            context.draw(Text(item.label).font(.ui(11.5, .semibold)).foregroundStyle(active ? Theme.ink : Theme.dim),
                         at: CGPoint(x: p.x, y: p.y + (below ? 19 : -18)))
        }
    }
}

struct LiveField: View {
    @Environment(AppModel.self) private var app
    @Binding var items: [FieldItem]
    var side = false
    var draggable = true
    var onChange: (() -> Void)?

    var body: some View {
        SoundField(items: $items, yaw: app.hub.followsHead ? app.hub.head.sample.yaw : 0, side: side, draggable: draggable, onChange: onChange)
            .onAppear { app.mirrorItems = items }
            .onChange(of: items) { app.mirrorItems = items }
            .onDisappear { app.mirrorItems = [] }
    }
}

struct HeadNotice: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        if app.hub.head.source != .airpods {
            HStack(spacing: 8) {
                Circle().stroke(Theme.dim, lineWidth: 1.5).frame(width: 8, height: 8)
                Text(app.hub.head.available ? "Waiting for head tracking from your AirPods" : "Head tracking is not available here")
                    .font(.ui(12))
                    .foregroundStyle(Theme.dim)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .frame(height: 34)
            .card(12)
        }
    }
}
