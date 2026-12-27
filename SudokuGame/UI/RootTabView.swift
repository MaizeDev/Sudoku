//
//  RootTabView.swift
//  SudokuGame / UI
//
//  底部导航（系统 TabView，自带液态玻璃标签栏）。对局页不在标签栏内，全屏呈现。
//

import SwiftUI

struct RootTabView: View {
    @EnvironmentObject private var model: AppModel

    private enum Page: Hashable {
        case home, stats, settings
    }

    private struct Prompt {
        let date: String
        var level: Difficulty? = nil
        var ordinary: ((Difficulty) -> Void)? = nil
    }

    @State private var prompt: Prompt?

    private func newGame(_ level: Difficulty, ordinary: @escaping (Difficulty) -> Void) {
        let today = model.todayKey
        if model.dailyStatus(for: today) == .completed {
            ordinary(level)
        } else {
            let locked = model.dailyLockedDifficulty(dateKey: today) != nil
            prompt = Prompt(date: today, level: level) { choice in
                ordinary(locked ? level : choice)
            }
        }
    }

    private var selection: Binding<Page> {
        Binding(
            get: {
                switch model.route {
                case .stats: return .stats
                case .settings: return .settings
                case .home, .game: return .home
                }
            },
            set: { page in
                switch page {
                case .home: model.route = .home
                case .stats: model.route = .stats
                case .settings: model.route = .settings
                }
            }
        )
    }

    var body: some View {
        TabView(selection: selection) {
            Tab("首页", systemImage: "house.fill", value: Page.home) {
                NavigationStack {
                    HomeView(onSelectDay: { prompt = Prompt(date: $0) }, onNewGame: newGame)
                }
            }
            Tab("统计", systemImage: "chart.bar.fill", value: Page.stats) {
                NavigationStack { StatsView() }
            }
            Tab("设置", systemImage: "gearshape.fill", value: Page.settings) {
                NavigationStack { SettingsView() }
            }
        }
        .disabled(prompt != nil)
        .accessibilityHidden(prompt != nil)
        .overlay {
            if let request = prompt {
                DailyChallengePrompt(dateKey: request.date,
                                     difficulty: model.dailyLockedDifficulty(dateKey: request.date) ?? request.level ?? model.mainDifficulty,
                                     ordinary: request.ordinary) {
                    prompt = nil
                }
            }
        }
    }
}
