//
//  HomeView.swift
//  SudokuGame / UI
//
//  首页：整月日历 → 继续游戏 → 难度选择（样式可在设置中切换）。
//  竖屏单列，横屏双列。
//

import SwiftUI

/// 首页新游戏的次选操作保留各入口原来的普通开局流程。
typealias NewGameAction = (Difficulty, @escaping (Difficulty) -> Void) -> Void

struct HomeView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize

    let onSelectDay: (String) -> Void
    let onNewGame: NewGameAction

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width >= 690 && geo.size.width > geo.size.height && !typeSize.isAccessibilitySize
            ScrollView {
                let layout = wide ? AnyLayout(HStackLayout(spacing: 24))
                                  : AnyLayout(VStackLayout(spacing: 24))
                layout {
                    MonthCalendarView(onSelectDay: onSelectDay)
                    GlassEffectContainer(spacing: 8) { actions }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 16)
                .frame(maxWidth: wide ? 920 : 520)
                .frame(maxWidth: .infinity, minHeight: geo.size.height, alignment: wide ? .center : .top)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(AmbientBackground())
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
    }

    private var actions: some View {
        VStack(spacing: 12) {
            if let s = model.session, !s.isCompleted {
                ContinueCardView(session: s)
            }
            if model.isGeneratingPuzzle {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("生成题目中…").font(.caption).foregroundStyle(palette.textSecondary)
                }
                .accessibilityIdentifier("home_generating")
            }
            DifficultyPickerView(onNewGame: onNewGame)
        }
    }
}

/// 由首页发起新局：若存在未完成对局则先请求确认。
@MainActor
public enum SessionStarter {
    public static func start(difficulty: Difficulty, model: AppModel) {
        if let s = model.session, !s.isCompleted {
            model.pendingNewGameDifficulty = difficulty
            model.showAbandonConfirm = true
        } else {
            model.startNewGame(difficulty: difficulty)
        }
    }
}
