import SwiftUI

/// One tile on the board is lighter than the rest. A wrong tap costs a board.
struct OddTileMissionView: View {
    let config: MissionConfig
    let activity: () -> Void
    let complete: () -> Void

    @State private var board: OddTileBoard?
    @State private var solved = 0
    @State private var wrong = 0

    var body: some View {
        VStack(spacing: 18) {
            Text("\(min(solved + 1, config.count)) of \(config.count)")
                .font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            Text("Tap the lighter tile").font(.title2.bold())
            if let board {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: board.side), spacing: 8) {
                    ForEach(0..<(board.side * board.side), id: \.self) { i in
                        Button { tap(i) } label: {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(Color(hue: board.hue, saturation: 0.55, brightness: i == board.odd ? 0.62 + board.difference : 0.62))
                                .aspectRatio(1, contentMode: .fit)
                        }
                        .buttonStyle(.plain)
                        // This puzzle is visual only. The backup mission below works with VoiceOver.
                        .accessibilityLabel("Tile \(i + 1)")
                    }
                }
                .padding(.horizontal)
                .modifier(ShakeEffect(shakes: CGFloat(wrong)))
            }
            Text(wrong > 0 ? "A wrong tap adds a board." : " ").font(.footnote).foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
        .onAppear { if board == nil { deal() } }
    }

    private func deal() {
        var rng = SystemRandomNumberGenerator()
        board = OddTileBoard.make(level: config.difficulty.rawValue, using: &rng)
    }

    private func tap(_ i: Int) {
        activity()
        if i == board?.odd {
            Haptics.medium()
            solved += 1
            if solved >= config.count { complete(); return }
        } else {
            Haptics.error()
            solved = max(0, solved - 1)
            withAnimation(.default) { wrong += 1 }
        }
        deal()
    }
}
