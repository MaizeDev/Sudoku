//
//  DifficultySheetButton.swift
//  SudokuGame / UI
//
//  样式三：首页只放「新游戏」，点开底部弹层再选难度。
//

import SwiftUI

struct DifficultySheetButton: View {
    let onNewGame: NewGameAction
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var palette
    @State private var showSheet = false
    @State private var picked: Difficulty?

    var body: some View {
        NewGameButton {
            onNewGame(model.settings.lastPickedDifficulty) { _ in showSheet = true }
        }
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
