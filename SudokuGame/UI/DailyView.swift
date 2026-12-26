//
//  DailyView.swift
//  SudokuGame / UI
//
//  每日挑战页：默认主力难度、可切换难度、每日状态。
//

import SwiftUI

public struct DailyView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize

    public init() {}

    @State private var showRules = false

    public var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                dateHeader
                statusCard
                difficultySection
                actionButton
            }
            .padding(.horizontal, 20).padding(.top, 10).padding(.bottom, 12)
            .frame(maxWidth: 620).frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(AmbientBackground())
        .toolbar {
            Button("规则", systemImage: "info.circle") { showRules = true }
        }
        .alert("规则", isPresented: $showRules) {
            Button("知道了", role: .cancel) {}
        } message: {
            Text("每天每个难度各一道题，题库按难度循环。填数、记笔记或使用提示后，当天难度锁定。任一难度完成即点亮当天。过期日可用主力难度补做，不计连胜。")
        }
        #if os(iOS)
        .navigationTitle("每日挑战")
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .homeBackToolbar()
    }

    private var dateHeader: some View {
        let date = model.dailySelectedDate
        let isToday = date == model.todayKey
        let layout = typeSize >= .xLarge ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            VStack(alignment: .leading, spacing: 2) {
                Text(isToday ? "今天" : "补做")
                    .font(.caption.weight(.semibold)).foregroundStyle(palette.hint)
                Text(date).font(.system(.title2, design: .rounded).weight(.bold)).foregroundStyle(palette.textPrimary)
            }
            Spacer()
            HStack(spacing: 6) {
                dayNavButton("chevron.left", enabled: true) {
                    model.dailySelectedDate = DateKey.adding(days: -1, to: model.dailySelectedDate)
                    model.refreshDailySelectionForDate()
                }
                Button("回到今天") {
                    model.dailySelectedDate = model.todayKey
                    model.refreshDailySelectionForDate()
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(palette.accent)
                .disabled(isToday)
                dayNavButton("chevron.right", enabled: date < model.todayKey) {
                    model.dailySelectedDate = DateKey.adding(days: 1, to: model.dailySelectedDate)
                    model.refreshDailySelectionForDate()
                }
                .opacity(date < model.todayKey ? 1 : 0.3)
            }
        }
        .card()
    }

    private func dayNavButton(_ symbol: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.subheadline.weight(.semibold))
                .frame(width: 34, height: 34)
                .background(Circle().fill(palette.surfaceAlt))
                .foregroundStyle(palette.accent)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(symbol == "chevron.left" ? "前一天" : "后一天")
    }

    private var statusCard: some View {
        let status = model.dailyStatus(for: model.dailySelectedDate)
        let rec = model.dailyRecords[model.dailySelectedDate]
        let streak = model.currentStreak
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 16))
        return layout {
            VStack(alignment: .leading, spacing: 6) {
                Text(statusText(status)).font(.headline).foregroundStyle(palette.textPrimary)
                if let rec {
                    Text("用时 \(TimeText.format(rec.seconds)) · 错误 \(rec.mistakes) · \(rec.difficulty.displayName)")
                        .font(.caption).foregroundStyle(palette.textSecondary)
                } else {
                    Text("每天 5 道题，每个难度各一道 · 所有玩家同一题").font(.caption).foregroundStyle(palette.textSecondary)
                }
            }
            Spacer()
            VStack(spacing: 2) {
                Label("\(streak)", systemImage: "flame.fill")
                    .font(.system(.title2, design: .rounded).weight(.bold)).foregroundStyle(palette.hint)
                Text("连续天数").font(.caption2).foregroundStyle(palette.textSecondary)
            }
        }
        .card()
    }

    private func statusText(_ s: DailyStatus) -> String {
        switch s {
        case .completed: return "本日已完成"
        case .inProgress: return "本日进行中"
        case .notStarted: return "本日未开始"
        }
    }

    private var difficultySection: some View {
        let date = model.dailySelectedDate
        let locked = model.dailyLockedDifficulty(dateKey: date)
        let isPast = date < model.todayKey
        let main = model.mainDifficulty
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("选择难度").font(.headline).foregroundStyle(palette.textPrimary)
                Spacer()
                if model.dailyStatus(for: date) == .completed {
                    Text("挑战已完成").font(.caption)
                } else if isPast && locked == nil {
                    Text("过期日仅主力难度：\(main.displayName)").font(.caption).foregroundStyle(palette.textSecondary)
                } else if locked != nil {
                    Text("已开始，难度已锁定").font(.caption).foregroundStyle(palette.hint)
                } else {
                    Text("默认主力难度：\(main.displayName)").font(.caption).foregroundStyle(palette.textSecondary)
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: typeSize >= .xxLarge ? 2 : 5)) {
                ForEach(Difficulty.allCases, id: \.self) { d in
                    let selected = model.dailySelectedDifficulty == d
                    let allowed = locked == nil && (date == model.todayKey || d == main)
                    Button {
                        model.dailySelectedDifficulty = d
                    } label: {
                        VStack(spacing: 6) {
                            Image(systemName: d.symbolName).font(.title3)
                            Text(d.displayName).font(.caption.weight(.semibold))
                        }
                        .foregroundStyle(selected ? palette.onAccent : palette.accent)
                        .frame(maxWidth: .infinity, minHeight: 64)
                        .background(RoundedRectangle(cornerRadius: 14).fill(selected ? palette.accent : palette.surfaceAlt))
                        .opacity(allowed || selected ? 1 : 0.4)
                    }
                    .buttonStyle(.plain)
                    .disabled(!allowed)
                    .accessibilityIdentifier("daily_difficulty_\(d.rawValue)")
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            Text(model.dailySelectedDifficulty.subtitle)
                .font(.caption).foregroundStyle(palette.textSecondary)
        }
        .card()
    }

    private var actionButton: some View {
        let status = model.dailyStatus(for: model.dailySelectedDate)
        let title: String = {
            switch status {
            case .completed: return "本日已完成"
            case .inProgress: return "继续挑战"
            default: return "开始挑战 · \(model.dailySelectedDifficulty.displayName)"
            }
        }()
        return Button {
            model.primaryDailyAction()
        } label: {
            Label(title, systemImage: status == .completed ? "checkmark.seal.fill" : "play.fill")
                .font(.headline)
                .frame(maxWidth: .infinity).padding(.vertical, 14)
                .background(RoundedRectangle(cornerRadius: 14).fill(status == .completed ? palette.surfaceAlt : palette.accent))
                .foregroundStyle(status == .completed ? palette.textSecondary : palette.onAccent)
        }
        .buttonStyle(.plain)
        .disabled(status == .completed)
        .accessibilityIdentifier("daily_primary")
    }
}
