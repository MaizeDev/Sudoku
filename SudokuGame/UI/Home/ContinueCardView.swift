//
//  ContinueCardView.swift
//  SudokuGame / UI
//
//  继续游戏卡片：迷你棋盘 + 进度，整张可点。
//

import SwiftUI

struct ContinueCardView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var scenePhase
    @State private var today = DateKey.key(for: DailyChallenge.now)
    let session: GameSession

    var body: some View {
        Button { model.continueGame() } label: {
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 14))
            layout {
                MiniBoardView(values: session.board.values.map { Int($0) },
                              givens: session.initialBoard.values.map { Int($0) })
                    .frame(width: 54, height: 54)
                VStack(alignment: .leading, spacing: 4) {
                    Text(challengeDate != nil ? "继续每日挑战" : "继续游戏")
                        .font(.headline)
                        .foregroundStyle(palette.textPrimary)
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(palette.textSecondary)
                        .monospacedDigit()
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !typeSize.isAccessibilitySize { Spacer(minLength: 4) }
                Image(systemName: "play.fill")
                    .font(.headline)
                    .foregroundStyle(palette.accent)
                    .frame(width: 40, height: 40)
                    .background(palette.accent.opacity(0.12), in: Circle())
                    .accessibilityHidden(true)
            }
            .padding(14)
            .contentShape(Rectangle())
            .glassSurface(radius: 24, interactive: true)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("home_continue")
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in today = model.todayKey }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { today = model.todayKey }
        }
    }

    private var challengeDate: String? {
        guard model.settings.continueCardStyle == .classic else { return nil }
        return model.challengeDate(for: session, on: today)
    }

    private var subtitle: String {
        let givens = session.initialBoard.values.filter { $0 != 0 }.count
        let filled = session.board.values.filter { $0 != 0 }.count - givens
        let mode = challengeDate.map { String($0.suffix(5)) } ?? session.puzzle.difficulty.displayName
        return "\(mode) · \(TimeText.format(session.elapsedSeconds)) · \(filled)/\(81 - givens) 格"
    }
}

private struct MiniBoardView: View {
    @Environment(\.palette) private var palette
    let values: [Int]
    let givens: [Int]

    var body: some View {
        Canvas { context, size in
            let cell = size.width / 9
            for i in 0..<min(values.count, 81) where values[i] != 0 {
                // 题目给定深一些，自己填的用主题色
                let rect = CGRect(x: CGFloat(i % 9) * cell, y: CGFloat(i / 9) * cell,
                                  width: cell, height: cell).insetBy(dx: 1.2, dy: 1.2)
                let color = givens[i] != 0 ? palette.textSecondary.opacity(0.55) : palette.accent
                context.fill(Path(roundedRect: rect, cornerRadius: 1), with: .color(color))
            }
            var lines = Path()
            for k in [3, 6] {
                let p = CGFloat(k) * cell
                lines.move(to: CGPoint(x: p, y: 0))
                lines.addLine(to: CGPoint(x: p, y: size.height))
                lines.move(to: CGPoint(x: 0, y: p))
                lines.addLine(to: CGPoint(x: size.width, y: p))
            }
            context.stroke(lines, with: .color(palette.gridStrong), lineWidth: 1)
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(palette.surface))
        .accessibilityHidden(true)
    }
}
