// Frame around an open toy: back button, title, and the toy itself.
import SwiftUI

struct ToyHost: View {
    @Environment(AppModel.self) private var app
    let toy: Toy
    let wide: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                IconButton(symbol: "chevron.left") { app.close() }
                Text(toy.title).font(.ui(19, .bold)).lineLimit(1)
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.top, wide ? 30 : 6)
            .padding(.bottom, 10)

            content
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 20)
                .onEnded { g in
                    if g.startLocation.x < 28, g.translation.width > 70 { app.close() }
                }
        )
    }

    @ViewBuilder
    private var content: some View {
        switch toy {
        case .stage: StageToy()
        case .song: SongToy()
        case .worlds: WorldsToy()
        case .compare: CompareToy()
        case .head: HeadToy()
        case .gestures: GesturesToy()
        case .games: GamesToy()
        case .tilt: TiltToy()
        case .hearing: HearingToy()
        case .mic: MicToy()
        }
    }
}
