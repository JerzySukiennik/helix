// Colours, type, motion and the small controls shared by every screen (Console look: matte cards on black, one accent).
import SwiftUI

enum Theme {
    static let background = Color.black
    static let card = Color(red: 17 / 255, green: 17 / 255, blue: 19 / 255)
    static let raised = Color(red: 25 / 255, green: 25 / 255, blue: 28 / 255)
    static let control = Color(red: 44 / 255, green: 44 / 255, blue: 48 / 255)
    static let line = Color(red: 29 / 255, green: 29 / 255, blue: 32 / 255)
    static let ink = Color(red: 243 / 255, green: 243 / 255, blue: 244 / 255)
    static let dim = Color(red: 139 / 255, green: 139 / 255, blue: 144 / 255)
    static let faint = Color(red: 72 / 255, green: 72 / 255, blue: 76 / 255)
    static let accent = Color(red: 242 / 255, green: 178 / 255, blue: 74 / 255)
    static let reveal = Animation.timingCurve(0.2, 0.85, 0.2, 1, duration: 0.5)
    static let quick = Animation.timingCurve(0.2, 0.85, 0.2, 1, duration: 0.25)
    static let enter = Animation.spring(response: 0.5, dampingFraction: 0.92)
    static var still = false
}

extension Font {
    static func ui(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight)
    }

    static func mono(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }
}

struct PressStyle: ButtonStyle {
    var scale: CGFloat = 0.96

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(Theme.quick, value: configuration.isPressed)
    }
}

struct Cascade: ViewModifier {
    let index: Int
    @State private var shown = Theme.still

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .blur(radius: shown ? 0 : 6)
            .offset(y: shown ? 0 : 10)
            .onAppear {
                withAnimation(Theme.enter.delay(Double(index) * 0.045)) { shown = true }
            }
    }
}

extension View {
    func cascade(_ index: Int) -> some View {
        modifier(Cascade(index: index))
    }

    func card(_ radius: CGFloat = 22, fill: Color = Theme.card) -> some View {
        background(fill, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

struct Segmented<T: Hashable>: View {
    let options: [(value: T, label: String)]
    @Binding var selection: T
    var enabled = true
    @Namespace private var space

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options.indices, id: \.self) { i in
                let option = options[i]
                Button {
                    withAnimation(Theme.quick) { selection = option.value }
                } label: {
                    Text(option.label)
                        .font(.ui(12.5, .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .foregroundStyle(selection == option.value ? Theme.ink : Theme.dim)
                        .frame(maxWidth: .infinity)
                        .frame(height: 30)
                        .background {
                            if selection == option.value {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(Theme.control)
                                    .matchedGeometryEffect(id: "selection", in: space)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(Theme.raised, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .opacity(enabled ? 1 : 0.45)
        .allowsHitTesting(enabled)
    }
}

struct Switch: View {
    @Binding var isOn: Bool

    var body: some View {
        Button {
            withAnimation(Theme.quick) { isOn.toggle() }
        } label: {
            Capsule()
                .fill(isOn ? Theme.accent : Theme.control)
                .frame(width: 38, height: 23)
                .overlay(alignment: isOn ? .trailing : .leading) {
                    Circle().fill(.white).frame(width: 19, height: 19).padding(2)
                }
        }
        .buttonStyle(.plain)
    }
}

struct ThinSlider: View {
    @Binding var value: Double
    var onEditing: ((Bool) -> Void)?

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let v = min(1, max(0, value))
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.control).frame(height: 2)
                Capsule().fill(Theme.ink).frame(width: 10 + (w - 20) * v, height: 2)
                Circle()
                    .fill(Theme.ink)
                    .frame(width: 20, height: 20)
                    .shadow(color: .black.opacity(0.5), radius: 2, y: 1)
                    .offset(x: (w - 20) * v)
            }
            .frame(height: 28)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { g in
                        onEditing?(true)
                        value = min(1, max(0, (g.location.x - 10) / max(1, w - 20)))
                    }
                    .onEnded { _ in onEditing?(false) }
            )
        }
        .frame(height: 28)
    }
}

struct SliderRow: View {
    let label: String
    let text: String
    @Binding var value: Double

    var body: some View {
        VStack(spacing: 2) {
            HStack {
                Text(label).font(.ui(12)).foregroundStyle(Theme.dim)
                Spacer()
                Text(text).font(.mono(12)).foregroundStyle(Theme.ink)
            }
            ThinSlider(value: $value)
        }
    }
}

struct PrimaryButton: View {
    let title: String
    var filled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.ui(15, .semibold))
                .foregroundStyle(filled ? Color.black : Theme.ink)
                .frame(maxWidth: .infinity)
                .frame(height: 46)
                .background(filled ? Theme.accent : Theme.raised, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(PressStyle(scale: 0.97))
    }
}

struct IconButton: View {
    let symbol: String
    var size: CGFloat = 34
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.ink)
                .frame(width: size, height: size)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(PressStyle())
    }
}

struct Row<Trailing: View>: View {
    let title: String
    var dot = false
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 10) {
            if dot { Circle().fill(Theme.accent).frame(width: 8, height: 8) }
            Text(title).font(.ui(13.5, .medium)).foregroundStyle(Theme.ink)
            Spacer(minLength: 8)
            trailing
        }
        .padding(.horizontal, 12)
        .frame(height: 40)
        .card(12)
    }
}

struct SectionLabel: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.ui(12.5, .semibold))
            .foregroundStyle(Theme.dim)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 6)
            .padding(.top, 10)
            .padding(.bottom, 2)
    }
}
