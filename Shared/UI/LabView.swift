// The Lab: AirPods status card on top, then a grid of small matte tiles, one per toy.
import SwiftUI

struct LabView: View {
    @Environment(AppModel.self) private var app
    let wide: Bool

    private var columns: [GridItem] {
        wide ? [GridItem(.adaptive(minimum: 170, maximum: 240), spacing: 10)] : [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                if wide {
                    Text("Lab")
                        .font(.ui(28, .bold))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 6)
                        .padding(.bottom, 4)
                } else {
                    PodsCard().cascade(0)
                }
                ForEach(Array(Toy.groups.enumerated()), id: \.element) { index, group in
                    SectionLabel(text: group).cascade(index * 3 + 1)
                    LazyVGrid(columns: columns, spacing: 10) {
                        ForEach(Array(Toy.allCases.filter { $0.group == group }.enumerated()), id: \.element) { offset, toy in
                            ToyTile(toy: toy).cascade(index * 3 + 2 + offset)
                        }
                    }
                    .padding(.top, 6)
                }
            }
            .padding(.horizontal, wide ? 22 : 12)
            .padding(.top, wide ? 20 : 6)
            .padding(.bottom, 16)
            .frame(maxWidth: 1100)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .onAppear { app.wake() }
        .simultaneousGesture(DragGesture(minimumDistance: 2).onChanged { _ in app.wake() })
        #if os(macOS)
        .onContinuousHover { _ in app.wake() }
        #endif
    }
}

struct ToyTile: View {
    @Environment(AppModel.self) private var app
    let toy: Toy

    var body: some View {
        Button {
            app.open(toy)
        } label: {
            ZStack(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: 2) {
                    Spacer(minLength: 0)
                    Text(toy.title)
                        .font(.ui(14.5, .semibold))
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(toy.subtitle)
                        .font(.ui(11))
                        .foregroundStyle(Theme.dim)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                Glyph(toy: toy, active: app.lively && app.openToy == nil && app.tab == .lab)
                    .frame(width: 40, height: 40)
                    .offset(x: -4, y: -4)
                Text(toy.meta)
                    .font(.mono(10))
                    .foregroundStyle(Theme.faint)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .padding(14)
            .frame(height: 112)
            .card(20)
            .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(PressStyle())
        .onGeometryChange(for: CGRect.self) { proxy in
            proxy.frame(in: .named("root"))
        } action: { frame in
            app.frames[toy] = frame
        }
    }
}

struct PodsCard: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let pods = app.pods
        VStack(spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(pods.connected ? pods.name : "AirPods")
                    .font(.ui(15.5, .semibold))
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text(pods.modeLabel)
                    .font(.ui(11.5))
                    .foregroundStyle(Theme.dim)
                    .lineLimit(1)
            }
            HStack(spacing: 10) {
                BatteryBar(label: "Left", value: pods.left)
                BatteryBar(label: "Right", value: pods.right)
                BatteryBar(label: "Case", value: pods.pod)
            }
            Segmented(options: ListeningMode.order.map { ($0, $0.short) },
                      selection: Binding(get: { pods.mode ?? .off }, set: { pods.set($0) }),
                      enabled: pods.connected && pods.canSwitch)
        }
        .padding(.horizontal, 16)
        .padding(.top, 15)
        .padding(.bottom, 14)
        .card(22)
    }
}

struct BatteryBar: View {
    let label: String
    let value: Int?

    var body: some View {
        VStack(spacing: 5) {
            HStack {
                Text(label).font(.ui(11)).foregroundStyle(Theme.dim)
                Spacer()
                Text(value.map(String.init) ?? "--").font(.mono(11, .medium)).foregroundStyle(value == nil ? Theme.faint : Theme.ink)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.control)
                    Capsule().fill(Theme.ink).frame(width: geo.size.width * Double(value ?? 0) / 100)
                }
            }
            .frame(height: 3)
        }
        .frame(maxWidth: .infinity)
    }
}
