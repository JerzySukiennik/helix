// Mac-only screens: the big-screen mirror of what the iPhone is doing, and the small panel behind the menu bar icon.
import SwiftUI
import simd

struct MirrorView: View {
    @Environment(AppModel.self) private var app
    @State private var stage = HeadScene()
    @State private var items: [FieldItem] = []

    var body: some View {
        let frame = app.link.frame
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(frame?.title ?? "Mirror").font(.ui(28, .bold))
                Spacer()
                Text(frame == nil ? "waiting for the iPhone" : "live from the iPhone").font(.ui(12.5)).foregroundStyle(Theme.dim)
            }
            .padding(.horizontal, 6)

            HStack(spacing: 12) {
                SceneContainer(stage: stage)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                SoundField(items: $items, yaw: frame?.yaw ?? 0, draggable: false)
                    .card(22)
            }
            .frame(maxHeight: .infinity)

            HStack(spacing: 10) {
                Readout(label: "Turn", value: frame?.yaw ?? 0)
                Readout(label: "Nod", value: frame?.pitch ?? 0)
                Readout(label: "Tilt", value: frame?.roll ?? 0)
            }
        }
        .padding(.horizontal, 22)
        .padding(.top, 20)
        .padding(.bottom, 16)
        .onChange(of: frame?.yaw) { apply(frame) }
        .onChange(of: frame?.items.count) { apply(frame) }
        .onAppear { apply(frame) }
    }

    private func apply(_ frame: LinkFrame?) {
        guard let frame else { return }
        if frame.q.count == 4 {
            stage.apply(simd_quatd(ix: frame.q[0], iy: frame.q[1], iz: frame.q[2], r: frame.q[3]))
        }
        items = frame.items.map { FieldItem(id: $0.id, label: $0.label, x: $0.x, y: $0.y, muted: $0.muted) }
    }
}

struct MenuPanel: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(spacing: 10) {
            PodsCard()
            HStack(spacing: 8) {
                PrimaryButton(title: "Open Helix", filled: false) {
                    NSApp.activate(ignoringOtherApps: true)
                    if let window = NSApp.windows.first(where: { $0.canBecomeMain }) {
                        window.makeKeyAndOrderFront(nil)
                    } else {
                        openWindow(id: "main")
                    }
                }
                PrimaryButton(title: "Quit", filled: false) { NSApp.terminate(nil) }
            }
        }
        .padding(12)
        .frame(width: 300)
        .background(Color.black)
        .foregroundStyle(Theme.ink)
        .environment(\.colorScheme, .dark)
    }
}

struct MenuLabel: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let levels = [app.pods.left, app.pods.right].compactMap { $0 }
        HStack(spacing: 4) {
            Image(systemName: "airpodspro")
            if app.pods.connected, let low = levels.min() { Text("\(low)%") }
        }
    }
}

struct IconArt: View {
    let rounded: Bool

    var body: some View {
        Canvas { context, size in
            let s = size.width
            let inset = rounded ? s * 0.098 : 0
            let box = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
            let shape = rounded ? Path(roundedRect: box, cornerRadius: box.width * 0.225, style: .continuous) : Path(box)
            context.fill(shape, with: .color(Color(red: 11 / 255, green: 11 / 255, blue: 12 / 255)))
            let c = CGPoint(x: s / 2, y: s / 2)
            let k = box.width / 1024
            let outer = 300 * k, inner = 112 * k
            context.stroke(Path(ellipseIn: CGRect(x: c.x - outer, y: c.y - outer, width: outer * 2, height: outer * 2)),
                           with: .color(Theme.ink.opacity(0.32)), style: StrokeStyle(lineWidth: 20 * k))
            context.stroke(Path(ellipseIn: CGRect(x: c.x - inner, y: c.y - inner, width: inner * 2, height: inner * 2)),
                           with: .color(Theme.ink), style: StrokeStyle(lineWidth: 30 * k))
            let a = -0.72
            let d = 50 * k
            let p = CGPoint(x: c.x + cos(a) * outer, y: c.y + sin(a) * outer)
            context.fill(Path(ellipseIn: CGRect(x: p.x - d, y: p.y - d, width: d * 2, height: d * 2)), with: .color(Theme.accent))
        }
        .frame(width: 1024, height: 1024)
    }
}
