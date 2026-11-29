// Window layout: tabs (bottom bar on iPhone, side rail on wide windows) and the reveal that opens a toy out of its tile.
import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width >= 720
            ZStack {
                Theme.background.ignoresSafeArea()
                Group {
                    if wide {
                        HStack(spacing: 0) {
                            SideRail()
                            page(wide: true)
                        }
                    } else {
                        VStack(spacing: 0) {
                            page(wide: false)
                            TabBar()
                        }
                    }
                }
                .allowsHitTesting(app.openToy == nil)

                if let toy = app.openToy {
                    ToyHost(toy: toy, wide: wide)
                        .background(Theme.background.ignoresSafeArea())
                        .mask { RevealMask(origin: app.origin, size: geo.size, open: app.revealed) }
                        .zIndex(2)
                }
            }
        }
        .coordinateSpace(name: "root")
        .foregroundStyle(Theme.ink)
        .tint(Theme.accent)
    }

    @ViewBuilder
    private func page(wide: Bool) -> some View {
        switch app.tab {
        case .lab: LabView(wide: wide)
        case .show: ShowView(wide: wide)
        case .cockpit: CockpitView(wide: wide)
        case .mirror:
            #if os(macOS)
            MirrorView()
            #else
            LabView(wide: wide)
            #endif
        }
    }
}

struct RevealMask: View {
    let origin: CGRect
    let size: CGSize
    let open: Bool

    var body: some View {
        let full = CGRect(origin: .zero, size: size).insetBy(dx: -80, dy: -140)
        let start = origin == .zero ? CGRect(x: size.width / 2 - 60, y: size.height / 2 - 60, width: 120, height: 120) : origin
        let rect = open ? full : start
        RoundedRectangle(cornerRadius: open ? 60 : 20, style: .continuous)
            .frame(width: rect.width, height: rect.height)
            .position(x: rect.midX, y: rect.midY)
            .opacity(open || origin != .zero ? 1 : 0)
    }
}

struct TabBar: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        HStack(spacing: 0) {
            ForEach(app.tabs) { tab in
                Button {
                    withAnimation(Theme.quick) { app.tab = tab }
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: tab.symbol).font(.system(size: 19, weight: .regular)).frame(height: 24)
                        Text(tab.title).font(.ui(10, .semibold))
                    }
                    .foregroundStyle(app.tab == tab ? Theme.accent : Theme.faint)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 8)
                    .padding(.bottom, 4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .background(alignment: .top) { Theme.line.frame(height: 1) }
        .background(Color(red: 6 / 255, green: 6 / 255, blue: 7 / 255).ignoresSafeArea(edges: .bottom))
    }
}

struct SideRail: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Helix")
                .font(.ui(20, .bold))
                .padding(.horizontal, 8)
                .padding(.top, 6)
                .padding(.bottom, 6)
            PodsCard()
            VStack(spacing: 4) {
                ForEach(app.tabs) { tab in
                    Button {
                        withAnimation(Theme.quick) { app.tab = tab }
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: tab.symbol).font(.system(size: 15)).frame(width: 22)
                            Text(tab.title).font(.ui(14, .semibold))
                            Spacer()
                        }
                        .foregroundStyle(app.tab == tab ? Theme.ink : Theme.dim)
                        .padding(.horizontal, 12)
                        .frame(height: 38)
                        .background(app.tab == tab ? Theme.card : Color.clear, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.top, 6)
            Spacer()
        }
        .padding(14)
        .padding(.top, 18)
        .frame(width: 286)
        .onChange(of: app.link.connected) {
            if !app.link.connected, app.tab == .mirror { app.tab = .lab }
        }
        .background(alignment: .trailing) { Theme.line.frame(width: 1) }
    }
}
