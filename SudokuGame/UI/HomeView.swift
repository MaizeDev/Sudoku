//
//  HomeView.swift
//  SudokuGame / UI
//
//  首页：一屏铺满。标题 → 继续 / 每日 → 难度列表（入口与战绩在底部标签栏里）。
//  竖屏单列，横屏双列。
//

import SwiftUI

public struct HomeView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var palette

    public init() {}

    public var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width > geo.size.height
            // 页面高度锁定为可视高度，难度行自动撑满；仅极矮窗口才需要滚动。
            ScrollView {
                page(wide: wide)
                    .frame(height: max(geo.size.height, wide ? 340 : 540))
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .background(palette.background)
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
    }

    private func page(wide: Bool) -> some View {
        VStack(spacing: 0) {
            header
                .padding(.bottom, 18)
            if wide {
                HStack(alignment: .top, spacing: 16) {
                    VStack(spacing: 12) {
                        entryCards
                        Spacer(minLength: 0)
                    }
                    startSection
                }
            } else {
                entryCards
                startSection
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 18)
        .padding(.bottom, 12)
        .frame(maxWidth: wide ? 860 : 520)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    // MARK: 标题

    private var header: some View {
        HStack(spacing: 10) {
            Text("数独")
                .font(.system(size: 34, weight: .bold, design: .rounded))
                .foregroundStyle(palette.textPrimary)
            Spacer()
            HStack(spacing: 5) {
                Image(systemName: "flame.fill").foregroundStyle(palette.hint)
                Text("连胜 \(model.currentStreak) 天")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(palette.textPrimary)
            }
        }
    }

    // MARK: 继续 / 每日

    private var entryCards: some View {
        VStack(spacing: 0) {
            if let s = model.session, !s.isCompleted {
                entryRow(title: "继续游戏", subtitle: continueSubtitle(s), symbol: "play.fill",
                         highlighted: true, badge: nil) { model.continueGame() }
                    .accessibilityIdentifier("home_continue")
                Divider().overlay(palette.gridLine)
            }
            entryRow(title: "每日挑战", subtitle: "主力难度：\(model.mainDifficulty.displayName)", symbol: "calendar",
                     highlighted: false, badge: dailyStatusText) { model.openDaily() }
                .accessibilityIdentifier("home_daily")
        }
    }

    private func entryRow(title: String, subtitle: String, symbol: String, highlighted: Bool,
                          badge: String?, action: @escaping () -> Void) -> some View {
        let foreground = highlighted ? palette.accent : palette.textPrimary
        return Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(highlighted ? palette.accent : palette.hint)
                    .frame(width: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline).foregroundStyle(foreground)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(highlighted ? palette.accent.opacity(0.8) : palette.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                Spacer(minLength: 4)
                if let badge {
                    Text(badge).font(.caption.weight(.semibold)).foregroundStyle(palette.textSecondary)
                }
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(highlighted ? palette.accent : palette.textSecondary)
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 68)
            .contentShape(Rectangle())
            .background(highlighted ? palette.accent.opacity(0.08) : .clear)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var dailyStatusText: String {
        switch model.dailyStatus(for: model.todayKey) {
        case .completed: return "已完成"
        case .inProgress: return "进行中"
        case .notStarted: return "未开始"
        }
    }

    private func continueSubtitle(_ s: GameSession) -> String {
        let givens = s.initialBoard.values.filter { $0 != 0 }.count
        let filled = s.board.values.filter { $0 != 0 }.count - givens
        let mode = s.mode == .daily ? "每日 · \(s.dailyDate ?? "")" : s.puzzle.difficulty.displayName
        return "\(mode) · 已填 \(filled) 格 · \(TimeText.format(s.elapsedSeconds))"
    }

    // MARK: 开始新局

    private var startSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Divider().overlay(palette.gridLine)
                .padding(.bottom, 4)
            HStack(spacing: 8) {
                Text("开始新局").font(.headline).foregroundStyle(palette.textPrimary)
                Spacer()
                if model.isGeneratingPuzzle {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text("生成题目中…").font(.caption).foregroundStyle(palette.textSecondary)
                    }
                    .accessibilityIdentifier("home_generating")
                } else if let sug = model.suggestedDifficulty {
                    Text("试试「\(sug.displayName)」")
                        .font(.caption.weight(.semibold)).foregroundStyle(palette.accent)
                }
            }
            DifficultyButtonsView()
        }
    }
}

/// 首页「开始新局」的五难度列表：均分剩余高度。
public struct DifficultyButtonsView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var palette

    public init() {}

    public var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(Difficulty.allCases.enumerated()), id: \.element) { index, difficulty in
                if index > 0 {
                    Divider().overlay(palette.gridLine)
                }
                row(difficulty)
            }
        }
    }

    private func row(_ d: Difficulty) -> some View {
        Button {
            SessionStarter.start(difficulty: d, model: model)
        } label: {
            HStack(spacing: 14) {
                Image(systemName: d.symbolName)
                    .font(.headline)
                    .foregroundStyle(palette.accent)
                    .frame(width: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text(d.displayName).font(.headline).foregroundStyle(palette.textPrimary)
                    Text(d.subtitle)
                        .font(.caption)
                        .foregroundStyle(palette.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(palette.textSecondary)
            }
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 58, maxHeight: 76)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("start_\(d.rawValue)")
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
