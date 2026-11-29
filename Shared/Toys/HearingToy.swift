// Hearing: three quick listening checks. How high and low you hear, left and right balance, and whether the ear tips seal.
import SwiftUI
import Observation

@Observable
final class HearingModel {
    enum Test: String, CaseIterable {
        case range, balance, seal
    }

    enum Sweep {
        case high, low
    }

    var test: Test = .range
    var sweep: Sweep?
    var frequency = 0.0
    var high: Double?
    var low: Double?
    var balanceOn = false
    var pan = 0.5
    var sealOn = false
    var sealSide = ""
    var sealAnswer: String?
    @ObservationIgnored private weak var hub: AudioHub?
    @ObservationIgnored private let tone = ToneNode()
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var started = Date()

    func setup(_ hub: AudioHub) {
        self.hub = hub
        hub.engine.attachDirect(tone.node, format: tone.format)
        hub.engine.start()
    }

    func stopAll() {
        timer?.invalidate()
        timer = nil
        tone.silence()
        tone.set(pulse: 0)
        sweep = nil
        balanceOn = false
        sealOn = false
        sealSide = ""
    }

    func select(_ next: Test) {
        stopAll()
        test = next
    }

    func start(_ kind: Sweep) {
        stopAll()
        hub?.engine.start()
        sweep = kind
        started = Date()
        let from = kind == .high ? 8000.0 : 160.0
        let to = kind == .high ? 20000.0 : 18.0
        let length = kind == .high ? 26.0 : 22.0
        let level: Float = kind == .high ? 0.1 : 0.32
        frequency = from
        tone.set(frequency: from, left: level, right: level, pulse: 0)
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            guard let self else { return }
            let u = min(1, Date().timeIntervalSince(self.started) / length)
            self.frequency = from * pow(to / from, u)
            self.tone.set(frequency: self.frequency)
            if u >= 1 { self.mark() }
        }
    }

    func mark() {
        guard let kind = sweep else { return }
        if kind == .high { high = frequency } else { low = frequency }
        stopAll()
    }

    func setBalance(on: Bool) {
        stopAll()
        guard on else { return }
        hub?.engine.start()
        balanceOn = true
        tone.set(frequency: 440, pulse: 1.6)
        applyPan()
    }

    func applyPan() {
        guard balanceOn else { return }
        let angle = pan * .pi / 2
        tone.set(left: Float(cos(angle)) * 0.22, right: Float(sin(angle)) * 0.22)
    }

    var balanceText: String {
        let angle = min(.pi / 2 - 0.001, max(0.001, pan * .pi / 2))
        let db = 20 * log10(sin(angle) / cos(angle))
        if abs(db) < 0.4 { return "centred" }
        return String(format: "%@ +%.1f dB", db > 0 ? "right" : "left", abs(db))
    }

    func setSeal(on: Bool) {
        stopAll()
        guard on else { return }
        hub?.engine.start()
        sealOn = true
        sealAnswer = nil
        let notes = [38.0, 52.0, 70.0]
        var step = 0
        func play() {
            let leftTurn = step % 2 == 0
            sealSide = leftTurn ? "Left" : "Right"
            tone.set(frequency: notes[(step / 2) % notes.count], left: leftTurn ? 0.42 : 0, right: leftTurn ? 0 : 0.42, pulse: 0)
            step += 1
        }
        play()
        timer = Timer.scheduledTimer(withTimeInterval: 1.1, repeats: true) { _ in play() }
    }

    var sealAdvice: String {
        switch sealAnswer {
        case "Strong and equal": "Good seal on both sides. Bass and noise cancelling are working at their best."
        case "Left is weaker": "The left tip is leaking. Reseat it with a small twist, or try the next size up on the left."
        case "Right is weaker": "The right tip is leaking. Reseat it with a small twist, or try the next size up on the right."
        case "Barely there": "Both tips are leaking. Try larger tips. There are several sizes in the box."
        default: "You should feel a deep hum jump from ear to ear at the same strength."
        }
    }

    func teardown() {
        stopAll()
    }
}

struct HearingToy: View {
    @Environment(AppModel.self) private var app
    @State private var model = HearingModel()

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 10) {
            Segmented(options: [(HearingModel.Test.range, "Range"), (.balance, "Balance"), (.seal, "Seal")],
                      selection: Binding(get: { model.test }, set: { model.select($0) }))
                .cascade(1)

            Group {
                switch model.test {
                case .range: range
                case .balance: balance
                case .seal: seal
                }
            }
            .cascade(2)
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 12)
        .onAppear { model.setup(app.hub) }
        .onDisappear { model.teardown() }
    }

    private func panel(_ big: String, _ small: String) -> some View {
        VStack(spacing: 8) {
            Text(big)
                .font(.mono(44, .medium))
                .contentTransition(.numericText())
                .minimumScaleFactor(0.6)
                .lineLimit(1)
            Text(small).font(.ui(13)).foregroundStyle(Theme.dim).multilineTextAlignment(.center)
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity)
        .frame(minHeight: 170, maxHeight: 260)
        .card(22)
    }

    private func hertz(_ value: Double) -> String {
        value >= 1000 ? String(format: "%.1f kHz", value / 1000) : String(format: "%.0f Hz", value)
    }

    @ViewBuilder
    private var range: some View {
        if let kind = model.sweep {
            panel(hertz(model.frequency), kind == .high ? "The tone is climbing. Tap the moment it disappears." : "The tone is sinking. Tap the moment it disappears.")
            Spacer(minLength: 0)
            PrimaryButton(title: "I can't hear it any more") { model.mark() }
        } else {
            panel(model.high.map(hertz) ?? "--", model.high == nil ? "Find the highest pitch you can hear" : "your upper limit")
            HStack(spacing: 10) {
                result("Highest", model.high.map(hertz) ?? "--")
                result("Lowest", model.low.map(hertz) ?? "--")
            }
            Text("Young ears reach about 17 to 19 kHz, and the limit drops with age. Keep the volume around half. This is a quick check, not a medical test. The real one is in Settings, under your AirPods, Hearing Test.")
                .font(.ui(12.5))
                .foregroundStyle(Theme.dim)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 6)
            Spacer(minLength: 0)
            HStack(spacing: 10) {
                PrimaryButton(title: "Test low", filled: false) { model.start(.low) }
                PrimaryButton(title: "Test high") { model.start(.high) }
            }
        }
    }

    private func result(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.ui(11.5)).foregroundStyle(Theme.dim)
            Text(value).font(.mono(20, .medium))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .card(18)
    }

    @ViewBuilder
    private var balance: some View {
        panel(model.balanceOn ? model.balanceText : "L  R", "Slide until the beeps sit exactly in the middle of your head")
        VStack(spacing: 2) {
            HStack {
                Text("Left").font(.ui(12)).foregroundStyle(Theme.dim)
                Spacer()
                Text("Right").font(.ui(12)).foregroundStyle(Theme.dim)
            }
            ThinSlider(value: Binding(get: { model.pan }, set: { model.pan = $0; model.applyPan() }))
        }
        .padding(.horizontal, 6)
        HStack(spacing: 8) {
            PrimaryButton(title: "Left only", filled: false) { model.pan = 0; model.applyPan() }
            PrimaryButton(title: "Centre", filled: false) { model.pan = 0.5; model.applyPan() }
            PrimaryButton(title: "Right only", filled: false) { model.pan = 1; model.applyPan() }
        }
        Text("If the middle is not at zero, one tip may sit deeper than the other, or one ear hears this pitch a little better. You can set a permanent offset in Settings, Accessibility, Audio and Visual, Balance.")
            .font(.ui(12.5))
            .foregroundStyle(Theme.dim)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 6)
        Spacer(minLength: 0)
        PrimaryButton(title: model.balanceOn ? "Stop" : "Start") { model.setBalance(on: !model.balanceOn) }
    }

    @ViewBuilder
    private var seal: some View {
        panel(model.sealOn ? model.sealSide : "Seal", model.sealAdvice)
        if model.sealOn || model.sealAnswer != nil {
            VStack(spacing: 8) {
                ForEach(["Strong and equal", "Left is weaker", "Right is weaker", "Barely there"], id: \.self) { answer in
                    Button {
                        model.setSeal(on: false)
                        model.sealAnswer = answer
                    } label: {
                        HStack {
                            Text(answer).font(.ui(14, .medium))
                            Spacer()
                            if model.sealAnswer == answer { Circle().fill(Theme.accent).frame(width: 8, height: 8) }
                        }
                        .padding(.horizontal, 14)
                        .frame(height: 44)
                        .card(14)
                    }
                    .buttonStyle(PressStyle(scale: 0.98))
                }
            }
        }
        Text("Apple's own Ear Tip Fit Test uses the inward microphones: Settings, your AirPods, Ear Tip Fit Test.")
            .font(.ui(12.5))
            .foregroundStyle(Theme.dim)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 6)
        Spacer(minLength: 0)
        PrimaryButton(title: model.sealOn ? "Stop" : "Play the hum") { model.setSeal(on: !model.sealOn) }
    }
}
