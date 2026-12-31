//
//  GameSheets.swift
//  SudokuGame / UI
//
//  通关结算：彩带、奖章弹入、得分滚动累加与分项明细。
//

import SwiftUI

public struct CompletionSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let summary: AppModel.CompletionSummary

    @State private var appeared = false
    @State private var shownScore = 0
    @State private var shownLines = 0

    private var animate: Bool { model.animationsActive && !reduceMotion }

    public var body: some View {
        ZStack {
            AmbientBackground()
            if animate { FireworksView().ignoresSafeArea().accessibilityHidden(true) }
            ScrollView {
                VStack(spacing: 18) {
                    Spacer(minLength: 0)
                    medal
                    Text(summary.dailyDate != nil ? "每日挑战完成" : "恭喜完成")
                        .font(.largeTitle.weight(.heavy))
                        .foregroundStyle(palette.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    scoreCard
                    if summary.usedRevealHint { Text("已使用结果提示，本局不刷新最佳时间。").font(.footnote) }
                    if summary.isNewBest {
                        Label("刷新最佳时间", systemImage: "trophy.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(palette.hint)
                            .padding(.horizontal, 14).padding(.vertical, 7)
                            .glassEffect(.regular.tint(palette.hint.opacity(0.2)), in: Capsule())
                            .accessibilityIdentifier("completion_new_best")
                    }
                    Text("\(summary.difficulty.displayName) · 用时 \(TimeText.format(summary.seconds)) · 失误 \(summary.mistakes) · 提示 \(summary.hintsUsed)")
                        .font(.footnote)
                        .foregroundStyle(palette.textSecondary)
                    Spacer(minLength: 0)
                    buttons
                }
                .padding(22)
            }
            .scrollBounceBehavior(.basedOnSize)
            .defaultScrollAnchor(.center, for: .alignment)
        }
        .interactiveDismissDisabled(true)
        .task { await reveal() }
    }

    private var medal: some View {
        Image(systemName: "trophy.fill")
            .font(.system(size: 54))
            .foregroundStyle(palette.hint)
            .frame(width: 116, height: 116)
            .glassEffect(.regular.tint(palette.hint.opacity(0.25)), in: Circle())
            .symbolEffect(.bounce, value: appeared)
            .scaleEffect(appeared ? 1 : 0.2)
            .rotationEffect(.degrees(appeared ? 0 : -40))
    }

    private var scoreCard: some View {
        VStack(spacing: 8) {
            Text("\(shownScore)")
                .font(.system(size: 52, weight: .black, design: .rounded).monospacedDigit())
                .foregroundStyle(palette.accent)
                .accessibilityLabel("得分 \(summary.score)")
                .contentTransition(.numericText(value: Double(shownScore)))
            ForEach(Array(summary.scoreLines.enumerated()), id: \.element.id) { index, line in
                HStack {
                    Text(line.title).foregroundStyle(palette.textSecondary)
                    Spacer()
                    Text(line.points >= 0 ? "+\(line.points)" : "\(line.points)")
                        .font(.body.weight(.semibold).monospacedDigit())
                        .foregroundStyle(line.points < 0 ? palette.wrong : palette.textPrimary)
                }
                .opacity(index < shownLines ? 1 : 0)
                .offset(y: index < shownLines ? 0 : 10)
            }
        }
        .frame(maxWidth: .infinity)
        .card(radius: 26)
    }

    private var buttons: some View {
        VStack(spacing: 10) {
            // 历史补卡同一天只能完成一次，不提供「再来一局」。
            if summary.mode != .daily {
                Button { model.playAgain() } label: {
                    Text("再来一局").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .buttonStyle(.glassProminent)
                .accessibilityIdentifier("completion_again")
            }
            Button { model.dismissCompletion() } label: {
                Text("返回").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            .buttonStyle(.glass)
            .accessibilityIdentifier("completion_home")
        }
        .controlSize(.large)
    }

    private func reveal() async {
        guard animate else {
            appeared = true
            shownLines = summary.scoreLines.count
            shownScore = summary.score
            return
        }
        withAnimation(.spring(duration: 0.6, bounce: 0.55)) { appeared = true }
        var running = 0
        for (index, line) in summary.scoreLines.enumerated() {
            do { try await Task.sleep(for: .seconds(0.3)) } catch { return }
            running += line.points
            withAnimation(.snappy) {
                shownLines = index + 1
                shownScore = max(0, running)
            }
        }
        withAnimation(.snappy) { shownScore = summary.score }
    }
}

/// 背景烟花：分批绽放的光点，带下坠和淡出。
private struct FireworksView: View {
    @Environment(\.palette) private var palette
    @State private var start = Date()
    @State private var finished = false

    var body: some View {
        TimelineView(.animation(paused: finished)) { timeline in
            Canvas { context, size in
                let t = timeline.date.timeIntervalSince(start)
                let colors = [palette.accent, palette.hint, palette.user]
                let spots: [(Double, Double)] = [(0.22, 0.16), (0.8, 0.22), (0.5, 0.09), (0.16, 0.42), (0.84, 0.46)]
                for (n, spot) in spots.enumerated() {
                    let p = (t - Double(n) * 0.38) / 1.3
                    guard p > 0, p < 1 else { continue }
                    let ease = 1 - pow(1 - p, 3)
                    for i in 0..<28 {
                        let angle = Double(i) / 28 * 2 * .pi
                        let reach = (i % 2 == 0 ? 95.0 : 60.0) * ease
                        let x = spot.0 * size.width + cos(angle) * reach
                        let y = spot.1 * size.height + sin(angle) * reach + 45 * p * p
                        let r = 3.2 * (1 - p) + 0.6
                        context.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)),
                                     with: .color(colors[n % 3].opacity(1 - p)))
                    }
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task {
            start = Date()
            do { try await Task.sleep(for: .seconds(3)) } catch { return }
            finished = true
        }
    }
}
