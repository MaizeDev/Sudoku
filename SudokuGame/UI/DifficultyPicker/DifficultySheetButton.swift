//
//  DifficultySheetButton.swift
//  SudokuGame / UI
//
//  首页只放「新游戏」，点开底部弹层再选难度。
//

import SwiftUI

struct DifficultyRequest: Identifiable {
    let id = UUID()
    let makeupDate: String?
}

struct DifficultySheetButton: View {
    @Binding var request: DifficultyRequest?
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var palette
    @State private var picked: (difficulty: Difficulty, makeupDate: String?)?

    var body: some View {
        NewGameButton { request = DifficultyRequest(makeupDate: nil) }
            .accessibilityIdentifier("home_new_game")
            // 等弹层收起后再开局，避免挡住替换确认框。取消不会产生选择。
            .sheet(item: $request, onDismiss: startPicked) { target in
                DifficultySheetContent { difficulty in
                    picked = (difficulty, target.makeupDate)
                    request = nil
                }
                .environmentObject(model)
                .environment(\.palette, palette)
            }
    }

    private func startPicked() {
        guard let choice = picked else { return }
        picked = nil
        if let date = choice.makeupDate {
            model.startDailyGame(dateKey: date, difficulty: choice.difficulty)
        } else {
            SessionStarter.start(difficulty: choice.difficulty, model: model)
        }
    }
}
