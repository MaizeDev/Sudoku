//
//  DifficultyCardView.swift
//  SudokuGame / UI
//
//  样式一：一张难度卡。点选或左右滑动切换，记住上次的难度。
//

import SwiftUI

struct DifficultyCardView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var selected: Difficulty { model.settings.lastPickedDifficulty }

    var body: some View {
        VStack(spacing: 12) {
            selector
            startButton
        }
        .padding(12)
        .glassSurface(radius: 26)
        .contentShape(Rectangle())
        .simultaneousGesture(swipe)
    }

    private var selector: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: typeSize >= .xxLarge ? 2 : 5)) {
            ForEach(Difficulty.allCases, id: \.self) { d in
                let on = d == selected
                Button { select(d) } label: {
                    VStack(spacing: 4) {
                        Image(systemName: d.symbolName).font(.body)
                        Text(d.displayName).font(.caption.weight(on ? .bold : .regular))
                    }
                    .foregroundStyle(on ? d.tint : palette.textSecondary)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(on ? d.tint.opacity(0.18) : .clear))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("pick_\(d.rawValue)")
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }

    /// 有未完成对局时让位给「继续游戏」，改用浅色按钮。
    private var startButton: some View {
        let hasGame = model.session.map { !$0.isCompleted } ?? false
        return Button {
            SessionStarter.start(difficulty: selected, model: model)
        } label: {
            Text("开始新游戏")
                .font(.headline)
                .foregroundStyle(hasGame ? selected.tint : palette.onAccent)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(Capsule().fill(hasGame ? selected.tint.opacity(0.18) : selected.tint))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("start_\(selected.rawValue)")
    }

    private var swipe: some Gesture {
        DragGesture(minimumDistance: 30).onEnded { value in
            let dx = value.translation.width
            guard abs(dx) > abs(value.translation.height) else { return }
            if let d = dx < 0 ? selected.next : selected.previous { select(d) }
        }
    }

    private func select(_ d: Difficulty) {
        guard d != selected else { return }
        Haptics.shared.select(settings: model.settings)
        withAnimation(reduceMotion ? nil : .snappy) {
            model.settings.lastPickedDifficulty = d
        }
    }
}
