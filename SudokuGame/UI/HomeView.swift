//
//  HomeView.swift
//  SudokuGame / UI
//
//  首页：整月日历 → 继续游戏 → 难度选择（样式可在设置中切换）。
//  竖屏单列，横屏双列。
//

import SwiftUI

public struct HomeView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize

    public init() {}

    public var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width >= 690 && geo.size.width > geo.size.height && !typeSize.isAccessibilitySize
            // 页面至少占满可视高度；内容放不下时滚动。
            ScrollView {
                page(wide: wide)
                    .frame(minHeight: geo.size.height, alignment: .top)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(AmbientBackground())
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
    }

    /// 竖屏：整月日历在上，继续与开新局靠下。
    private func page(wide: Bool) -> some View {
        VStack(spacing: 12) {
            if wide {
                HStack(alignment: .top, spacing: 16) {
                    MonthCalendarView()
                    actions
                }
                Spacer(minLength: 0)
            } else {
                MonthCalendarView()
                Spacer(minLength: 0)
                actions
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 8)
        .padding(.bottom, 12)
        .frame(maxWidth: wide ? 860 : 520)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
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
            DifficultyPickerView()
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
