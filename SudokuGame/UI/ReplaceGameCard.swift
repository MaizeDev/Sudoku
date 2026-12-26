//
//  ReplaceGameCard.swift
//  SudokuGame / UI
//
//  开新局前的确认卡：展示会丢掉的进度，主推「继续当前对局」。
//

import SwiftUI

struct ReplaceGameCard: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var palette

    private var isPresented: Bool { model.showAbandonConfirm || model.pendingDaily != nil }

    var body: some View {
        ZStack(alignment: .bottom) {
            if isPresented {
                Color.black.opacity(0.45)
                    .ignoresSafeArea()
                    .onTapGesture(perform: cancel)
                    .transition(.opacity)
                ViewThatFits(in: .vertical) {
                    card.fixedSize(horizontal: false, vertical: true)
                    ScrollView { card }
                }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .animation(.spring(duration: 0.35, bounce: 0.2), value: isPresented)
    }

    private var card: some View {
        VStack(spacing: 16) {
            if let s = model.session { progressRow(s) }
            Button {
                cancel()
                model.continueGame()
            } label: {
                Label("继续这一局", systemImage: "play.fill")
                    .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            .buttonStyle(.glassProminent)

            Button(role: .destructive) {
                if model.pendingDaily != nil {
                    model.confirmDailyReplace()
                } else {
                    model.confirmReplaceAndStart()
                }
            } label: {
                Text(startTitle).font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            .buttonStyle(.glass)
            .accessibilityIdentifier("replace_confirm")

            Button("取消", action: cancel)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(palette.textSecondary)
                .buttonStyle(.plain)
        }
        .controlSize(.large)
        .padding(20)
        .frame(maxWidth: 440)
        .glassSurface(radius: 34)
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
        .accessibilityAddTraits(.isModal)
    }

    private func progressRow(_ s: GameSession) -> some View {
        let total = s.initialBoard.values.filter { $0 == 0 }.count
        let filled = total - s.board.values.filter { $0 == 0 }.count
        return HStack(spacing: 16) {
            ZStack {
                Circle().stroke(palette.accent.opacity(0.2), lineWidth: 6)
                Circle()
                    .trim(from: 0, to: total == 0 ? 0 : Double(filled) / Double(total))
                    .stroke(palette.accent, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Image(systemName: s.puzzle.difficulty.symbolName).foregroundStyle(palette.accent)
            }
            .frame(width: 56, height: 56)
            VStack(alignment: .leading, spacing: 3) {
                Text("还有一局没下完").font(.headline).foregroundStyle(palette.textPrimary)
                Text("\(s.puzzle.difficulty.displayName) · \(filled)/\(total) 格 · \(TimeText.format(s.elapsedSeconds))")
                    .font(.subheadline).foregroundStyle(palette.textSecondary)
            }
            Spacer(minLength: 0)
        }
    }

    private var startTitle: String {
        if model.pendingDaily != nil { return "放弃它，开始每日挑战" }
        return "放弃它，开始「\(model.pendingNewGameDifficulty?.displayName ?? "")」"
    }

    private func cancel() {
        if model.pendingDaily != nil { model.pendingDaily = nil }
        if model.showAbandonConfirm { model.cancelReplace() }
    }
}
