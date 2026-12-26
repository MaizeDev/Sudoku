//
//  DifficultySheetButton.swift
//  SudokuGame / UI
//
//  样式三：首页只放「新游戏」，点开底部弹层再选难度。
//

import SwiftUI

struct DifficultySheetButton: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var palette
    @State private var showSheet = false
    @State private var picked: Difficulty?

    var body: some View {
        let hasGame = model.session.map { !$0.isCompleted } ?? false
        return Button { showSheet = true } label: {
            Label("开始新游戏", systemImage: "plus")
                .font(.headline)
                .foregroundStyle(hasGame ? palette.accent : palette.onAccent)
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(Capsule().fill(hasGame ? palette.accentSoft : palette.accent))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("home_new_game")
        // 等弹层收起后再开局，避免「放弃当前对局」确认框被弹层挡住
        .sheet(isPresented: $showSheet, onDismiss: startPicked) {
            DifficultySheetContent { d in
                picked = d
                showSheet = false
            }
            .environmentObject(model)
            .environment(\.palette, palette)
        }
    }

    private func startPicked() {
        guard let d = picked else { return }
        picked = nil
        model.settings.lastPickedDifficulty = d
        SessionStarter.start(difficulty: d, model: model)
    }
}
