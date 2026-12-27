//
//  DifficultyGridView.swift
//  SudokuGame / UI
//
//  样式二：2×2 宫格 + 通栏「极限」，点一下直接开局。
//

import SwiftUI

struct DifficultyGridView: View {
    let onNewGame: NewGameAction
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        GlassEffectContainer(spacing: 4) {
            VStack(spacing: 10) {
                if typeSize.isAccessibilitySize {
                    tile(.easy); tile(.medium); tile(.hard); tile(.expert)
                } else {
                    HStack(spacing: 10) { tile(.easy); tile(.medium) }
                    HStack(spacing: 10) { tile(.hard); tile(.expert) }
                }
                tile(.extreme)
            }
        }
    }

    private func tile(_ d: Difficulty) -> some View {
        Button {
            onNewGame(d) { SessionStarter.start(difficulty: $0, model: model) }
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Image(systemName: d.symbolName).font(.title3).foregroundStyle(d.tint)
                    Spacer()
                    DifficultyDots(difficulty: d)
                }
                Text(d.displayName).font(.headline).foregroundStyle(palette.textPrimary)
                Text(d.subtitle)
                    .font(.caption2)
                    .foregroundStyle(palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .glassSurface(radius: 22, interactive: true)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("start_\(d.rawValue)")
    }
}
