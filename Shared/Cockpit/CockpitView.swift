// Cockpit: everything about the AirPods themselves (battery, mode, connection) and the doors to the encyclopedia, stem trainer and hardware test.
import SwiftUI
import Charts
import AVFoundation

enum CockpitPage: Hashable {
    case encyclopedia, trainer
}

struct CockpitView: View {
    @Environment(AppModel.self) private var app
    let wide: Bool
    @State private var page: CockpitPage?
    @AppStorage("menuBarIcon") private var menuBarIcon = true

    var body: some View {
        Group {
            switch page {
            case .encyclopedia: EncyclopediaView { page = nil }
            case .trainer: TrainerView { page = nil }
            case nil: home
            }
        }
        .animation(Theme.quick, value: page)
    }

    private var home: some View {
        ScrollView {
            VStack(spacing: 10) {
                if wide {
                    Text("Cockpit")
                        .font(.ui(28, .bold))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 6)
                } else {
                    PodsCard().cascade(0)
                }

                BatteryHistory().cascade(1)

                VStack(spacing: 8) {
                    SectionLabel(text: "Connection")
                    Row(title: "Output") { value(RouteInfo.output) }
                    Row(title: "Sample rate") { value(RouteInfo.sampleRate, mono: true) }
                    Row(title: "Head tracking") {
                        value(app.hub.head.source == .airpods ? String(format: "on, %.0f Hz", app.hub.head.rate)
                              : (app.hub.head.available ? "waiting" : "not available"))
                    }
                    if let spatial = RouteInfo.systemSpatial {
                        Row(title: "System Spatial Audio") { value(spatial ? "on" : "off") }
                    }
                    Row(title: Support.device == "This Mac" ? "iPhone link" : "Mac link") {
                        value(app.link.connected ? "connected" : "not found")
                    }
                    #if os(macOS)
                    Row(title: "Menu bar icon") { Switch(isOn: $menuBarIcon) }
                    #endif
                }
                .cascade(2)

                VStack(spacing: 8) {
                    SectionLabel(text: "Explore")
                    NavRow(title: "Encyclopedia", detail: "Everything Pro 2 and Pro 3 can do", symbol: "book") { page = .encyclopedia }
                    NavRow(title: "Stem trainer", detail: "Learn every press and swipe", symbol: "hand.tap") { page = .trainer }
                    NavRow(title: "Hardware test", detail: "Check what works on this device", symbol: "stethoscope") {
                        app.hub.clearScene()
                        app.hub.engine.stop()
                        app.hub.head.stop()
                        app.showProbe = true
                    }
                }
                .cascade(3)
            }
            .padding(.horizontal, wide ? 22 : 12)
            .padding(.top, wide ? 20 : 6)
            .padding(.bottom, 16)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
    }

    private func value(_ text: String, mono: Bool = false) -> some View {
        Text(text).font(mono ? .mono(12.5) : .ui(12.5)).foregroundStyle(Theme.dim).lineLimit(1)
    }
}

struct NavRow: View {
    let title: String
    let detail: String
    let symbol: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol).font(.system(size: 16)).frame(width: 26).foregroundStyle(Theme.ink)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.ui(14.5, .semibold))
                    Text(detail).font(.ui(11.5)).foregroundStyle(Theme.dim).lineLimit(1)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.faint)
            }
            .padding(.horizontal, 14)
            .frame(height: 56)
            .card(16)
        }
        .buttonStyle(PressStyle(scale: 0.98))
    }
}

struct BatteryHistory: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let history = app.pods.history
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Battery").font(.ui(15.5, .semibold))
                Spacer()
                Text(history.count > 1 ? "since you opened Helix" : "a trace appears after a few minutes")
                    .font(.ui(11.5)).foregroundStyle(Theme.dim)
            }
            if history.count > 1 {
                Chart {
                    ForEach(history) { reading in
                        if let left = reading.left {
                            LineMark(x: .value("Time", reading.time), y: .value("Level", left), series: .value("Side", "Left"))
                                .foregroundStyle(Theme.ink)
                        }
                        if let right = reading.right {
                            LineMark(x: .value("Time", reading.time), y: .value("Level", right), series: .value("Side", "Right"))
                                .foregroundStyle(Theme.accent)
                        }
                    }
                }
                .chartYScale(domain: 0...100)
                .chartYAxis {
                    AxisMarks(values: [0, 50, 100]) { _ in
                        AxisGridLine().foregroundStyle(Theme.line)
                        AxisValueLabel().foregroundStyle(Theme.dim)
                    }
                }
                .chartXAxis {
                    AxisMarks { _ in AxisValueLabel(format: .dateTime.hour().minute()).foregroundStyle(Theme.dim) }
                }
                .frame(height: 120)
            } else {
                HStack(spacing: 10) {
                    BatteryBar(label: "Left", value: app.pods.left)
                    BatteryBar(label: "Right", value: app.pods.right)
                    BatteryBar(label: "Case", value: app.pods.pod)
                }
            }
        }
        .padding(16)
        .card(22)
    }
}

enum RouteInfo {
    static var output: String {
        #if os(iOS)
        return AVAudioSession.sharedInstance().currentRoute.outputs.first?.portName ?? "none"
        #else
        return MacAudio.defaultOutputName()
        #endif
    }

    static var sampleRate: String {
        #if os(iOS)
        return String(format: "%.1f kHz", AVAudioSession.sharedInstance().sampleRate / 1000)
        #else
        return String(format: "%.1f kHz", MacAudio.defaultOutputRate() / 1000)
        #endif
    }

    static var systemSpatial: Bool? {
        #if os(iOS)
        return AVAudioSession.sharedInstance().currentRoute.outputs.first?.isSpatialAudioEnabled
        #else
        return nil
        #endif
    }
}
