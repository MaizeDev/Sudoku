//
//  HomeView.swift
//  SudokuGame / UI
//
//  首页：整月日历 → 继续游戏 → 新游戏按钮。
//  竖屏单列，横屏双列。
//

import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize

    let onResult: (String) -> Void
    @State private var picker: DifficultyRequest?

    private var resumableSession: GameSession? {
        guard let session = model.session, !session.isCompleted else { return nil }
        return session
    }

    private func selectDay(_ date: String) {
        switch model.dailyStatus(for: date) {
        case .completed: onResult(date)
        case .inProgress: model.continueGame()
        case .notStarted:
            picker = DifficultyRequest(makeupDate: date == model.todayKey ? nil : date)
        }
    }

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width >= 690 && geo.size.width > geo.size.height && !typeSize.isAccessibilitySize
            let session = resumableSession
            let centerActions = !wide && session == nil
            let verticalPadding: CGFloat = 16
            ScrollView {
                let layout = wide ? AnyLayout(HStackLayout(spacing: 24))
                                  : AnyLayout(VStackLayout(spacing: centerActions ? 0 : 24))
                layout {
                    MonthCalendarView(onSelectDay: selectDay)
                    // 没有继续卡时，将剩余高度平分；日历更高时仍可滚动。
                    if centerActions { Spacer(minLength: 24) }
                    GlassEffectContainer(spacing: 8) { actions(session: session) }
                    if centerActions { Spacer(minLength: 8) }
                }
                .frame(minHeight: centerActions ? max(0, geo.size.height - 2 * verticalPadding) : nil)
                .padding(.horizontal, 18)
                .padding(.vertical, verticalPadding)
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

    private func actions(session: GameSession?) -> some View {
        VStack(spacing: 24) {
            if let session {
                ContinueCardView(session: session)
            }
            if model.isGeneratingPuzzle {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("生成题目中…").font(.caption).foregroundStyle(palette.textSecondary)
                }
                .accessibilityIdentifier("home_generating")
            }
            DifficultySheetButton(request: $picker)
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
