// Single screen that runs the guided hardware test and shows what to do next in large type.
import SwiftUI

struct ProbeView: View {
    @State private var probe = Probe()
    var close: (() -> Void)?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Helix").font(.system(size: 15, weight: .semibold))
                Spacer()
                if let close, !probe.running {
                    Button(probe.finished ? "Otwórz Helix" : "Pomiń") { close() }
                        .font(.system(size: 14, weight: .semibold))
                        .buttonStyle(.plain)
                        .foregroundStyle(probe.finished ? Color.white : Color.secondary)
                } else {
                    Text("test sprzętu").font(.system(size: 13)).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 18)

            Spacer(minLength: 20)

            Text(probe.question ?? probe.prompt)
                .font(.system(size: 30, weight: .bold))
                .multilineTextAlignment(.center)
                .lineSpacing(2)
                .padding(.horizontal, 22)
                .contentTransition(.opacity)
                .animation(.easeOut(duration: 0.25), value: probe.prompt)
                .animation(.easeOut(duration: 0.25), value: probe.question)

            if probe.question == nil, !probe.note.isEmpty {
                Text(probe.note)
                    .font(.system(size: 15))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 30)
                    .padding(.top, 14)
            }

            if probe.running, probe.head.source == .airpods, probe.question == nil {
                Text(String(format: "obrót %+.0f°   góra %+.0f°   przechył %+.0f°",
                            probe.head.sample.yaw * 57.2958, probe.head.sample.pitch * 57.2958, probe.head.sample.roll * 57.2958))
                    .font(.system(size: 13, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .padding(.top, 22)
            }

            Spacer(minLength: 20)

            if probe.question != nil {
                VStack(spacing: 10) {
                    ForEach(probe.answers, id: \.self) { answer in
                        Button { probe.reply(answer) } label: {
                            Text(answer)
                                .font(.system(size: 17, weight: .semibold))
                                .frame(maxWidth: .infinity)
                                .frame(height: 52)
                                .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 24)
            } else if !probe.running {
                Button { probe.start() } label: {
                    Text(probe.finished ? "Powtórz test" : "Start")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.black)
                        .frame(maxWidth: .infinity)
                        .frame(height: 52)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 14))
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 24)
            } else {
                ProgressView(value: probe.progress)
                    .tint(.white)
                    .padding(.horizontal, 40)
            }

            Spacer().frame(height: 34)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black)
        .foregroundStyle(.white)
    }
}
