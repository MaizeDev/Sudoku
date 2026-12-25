//
//  CalendarView.swift
//  SudokuGame / UI
//
//  月视图日历：完成 / 进行中 / 未玩，完成度 x / 本月天数，连续天数；点击过去或今天的日期进入每日题。
//

import SwiftUI

public struct CalendarView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var palette
    @State private var month: Date = Date()

    public init() {}

    private let weekdaySymbols = ["日", "一", "二", "三", "四", "五", "六"]

    public var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                monthHeader
                summaryCard
                gridCard
                legend
            }
            .padding(.horizontal, 18).padding(.top, 8).padding(.bottom, 8)
            .frame(maxWidth: 620).frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(AmbientBackground())
        #if os(iOS)
        .navigationTitle("日历")
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .onAppear { month = Date() }
    }

    private var monthTitle: String {
        let cal = Calendar(identifier: .gregorian)
        let c = cal.dateComponents([.year, .month], from: month)
        return "\(c.year ?? 0) 年 \(c.month ?? 0) 月"
    }

    private var monthHeader: some View {
        HStack {
            Button { shiftMonth(-1) } label: {
                Image(systemName: "chevron.left").frame(width: 36, height: 36)
                    .background(Circle().fill(palette.surface))
            }.buttonStyle(.plain).foregroundStyle(palette.accent)
            Spacer()
            Text(monthTitle).font(.system(.title3, design: .rounded).weight(.bold)).foregroundStyle(palette.textPrimary)
            Spacer()
            Button { shiftMonth(1) } label: {
                Image(systemName: "chevron.right").frame(width: 36, height: 36)
                    .background(Circle().fill(palette.surface))
            }.buttonStyle(.plain).foregroundStyle(palette.accent)
                .disabled(isCurrentMonthOrLater)
                .opacity(isCurrentMonthOrLater ? 0.35 : 1)
        }
    }

    private var isCurrentMonthOrLater: Bool {
        let cal = Calendar(identifier: .gregorian)
        let a = cal.dateComponents([.year, .month], from: month)
        let b = cal.dateComponents([.year, .month], from: Date())
        return (a.year ?? 0, a.month ?? 0) >= (b.year ?? 0, b.month ?? 0)
    }

    private func shiftMonth(_ delta: Int) {
        if let d = Calendar(identifier: .gregorian).date(byAdding: .month, value: delta, to: month) {
            month = d
        }
    }

    private var days: [Date] { model.daysInMonth(of: month) }

    private var summaryCard: some View {
        let done = model.completionCountInMonth(month, records: model.dailyRecords)
        let total = days.count
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("本月完成度").font(.caption).foregroundStyle(palette.textSecondary)
                    Text("已完成 \(done) / \(total)").font(.system(.title2, design: .rounded).weight(.bold)).foregroundStyle(palette.textPrimary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("连续天数").font(.caption).foregroundStyle(palette.textSecondary)
                    HStack(spacing: 4) {
                        Image(systemName: "flame.fill").foregroundStyle(palette.hint)
                        Text("\(model.currentStreak) 天").font(.system(.title2, design: .rounded).weight(.bold)).foregroundStyle(palette.textPrimary)
                    }
                }
            }
            ProgressView(value: Double(done), total: Double(max(1, total))).tint(palette.accent)
        }
        .card()
    }

    private var gridCard: some View {
        let cal = Calendar(identifier: .gregorian)
        let first = days.first ?? Date()
        let firstWeekday = cal.component(.weekday, from: first) - 1 // 0 = 周日
        let leading = Array(repeating: nil as Date?, count: firstWeekday) + days.map { Optional($0) }
        let rows = stride(from: 0, to: leading.count, by: 7).map { Array(leading[$0..<min($0 + 7, leading.count)]) }
        return VStack(spacing: 8) {
            HStack(spacing: 0) {
                ForEach(weekdaySymbols, id: \.self) { w in
                    Text(w).font(.caption.weight(.semibold)).foregroundStyle(palette.textSecondary)
                        .frame(maxWidth: .infinity)
                }
            }
            ForEach(Array(rows.enumerated()), id: \.offset) { _, week in
                HStack(spacing: 0) {
                    ForEach(Array(week.enumerated()), id: \.offset) { _, date in
                        if let date {
                            dayCell(date)
                        } else {
                            Color.clear.frame(height: 44).frame(maxWidth: .infinity)
                        }
                    }
                    if week.count < 7 {
                        ForEach(0..<(7 - week.count), id: \.self) { _ in
                            Color.clear.frame(height: 44).frame(maxWidth: .infinity)
                        }
                    }
                }
            }
        }
        .card()
    }

    private func dayCell(_ date: Date) -> some View {
        let key = DateKey.key(for: date)
        let status = model.dailyStatus(for: key)
        let isToday = key == model.todayKey
        let isFuture = key > model.todayKey
        let day = Calendar(identifier: .gregorian).component(.day, from: date)
        let seconds = model.dailyPlayedSeconds(for: key)
        return Button {
            guard !isFuture else { return }
            model.dailySelectedDate = key
            model.refreshDailySelectionForDate()
            model.route = .daily
        } label: {
            VStack(spacing: 1) {
                Text("\(day)")
                    .font(.system(.subheadline, design: .rounded).weight(status == .completed ? .bold : .regular))
                    .foregroundStyle(isFuture ? palette.textSecondary.opacity(0.35) : (status == .completed ? palette.onAccent : palette.textPrimary))
                if status == .completed {
                    Text(seconds > 0 ? TimeText.format(seconds) : "完成")
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(palette.onAccent.opacity(0.9))
                        .lineLimit(1).minimumScaleFactor(0.6)
                } else if status == .inProgress {
                    Circle().fill(palette.hint).frame(width: 6, height: 6)
                } else {
                    Circle().fill(Color.clear).frame(width: 6, height: 6)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 40)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(status == .completed ? palette.accent : (status == .inProgress ? palette.accent.opacity(0.12) : palette.surfaceAlt.opacity(0.55)))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(isToday ? palette.hint : Color.clear, lineWidth: 2)
            )
            .padding(2)
        }
        .buttonStyle(.plain)
        .disabled(isFuture)
        .accessibilityIdentifier("calendar_\(key)")
        .accessibilityLabel("\(key) \(statusLabel(status))" + (isFuture ? " 未来" : ""))
    }

    private func statusLabel(_ s: DailyStatus) -> String {
        switch s {
        case .completed: return "已完成"
        case .inProgress: return "进行中"
        case .notStarted: return "未玩"
        }
    }

    private var legend: some View {
        HStack(spacing: 16) {
            legendDot(palette.accent, "已完成")
            legendDot(palette.accent.opacity(0.18), "进行中")
            legendDot(palette.surfaceAlt, "未玩")
            Spacer()
            Text("未来不可点").font(.caption2).foregroundStyle(palette.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 4)
    }

    private func legendDot(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 3).fill(color).frame(width: 12, height: 12)
            Text(text).font(.caption2).foregroundStyle(palette.textSecondary)
        }
    }
}
