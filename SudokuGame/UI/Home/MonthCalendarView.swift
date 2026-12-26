//
//  MonthCalendarView.swift
//  SudokuGame / UI
//
//  首页整月日历：点过去或今天的日期进入每日挑战。
//

import SwiftUI

struct MonthCalendarView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var month = Date()

    private var calendar: Calendar { Calendar(identifier: .gregorian) }

    var body: some View {
        VStack(spacing: 6) {
            header
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 4) {
                ForEach(["一", "二", "三", "四", "五", "六", "日"], id: \.self) { w in
                    Text(w).font(.caption2).dynamicTypeSize(...DynamicTypeSize.xxLarge).foregroundStyle(palette.textSecondary)
                }
                ForEach(0..<leadingBlanks, id: \.self) { i in
                    Color.clear.frame(height: 34).id("blank\(i)")
                }
                ForEach(model.daysInMonth(of: month), id: \.self) { day($0) }
            }
        }
        .padding(12)
        .glassSurface(radius: 24)
    }

    private var header: some View {
        let c = calendar.dateComponents([.year, .month], from: month)
        let layout = typeSize >= .xxLarge ? AnyLayout(VStackLayout(spacing: 6)) : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            HStack(spacing: 6) {
                Text("\(c.month ?? 0) 月")
                    .font(.system(.title2, design: .rounded).weight(.bold))
                    .foregroundStyle(palette.textPrimary)
                Text(String(c.year ?? 0))
                    .font(.subheadline)
                    .foregroundStyle(palette.textSecondary)
            }
            Spacer()
            HStack(spacing: 6) {
                Image(systemName: "flame.fill").foregroundStyle(palette.hint)
                Text("\(model.currentStreak) 天")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(palette.textPrimary)
            }
            HStack(spacing: 8) {
                arrow("chevron.left", "上个月", enabled: true) { shift(-1) }
                arrow("chevron.right", "下个月", enabled: !isCurrentMonth) { shift(1) }
            }
        }
    }

    private func arrow(_ symbol: String, _ label: String, enabled: Bool,
                       action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.subheadline.weight(.semibold))
                .frame(width: 36, height: 36)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(palette.accent)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.3)
        .accessibilityLabel(label)
    }

    private var isCurrentMonth: Bool { calendar.isDate(month, equalTo: Date(), toGranularity: .month) }

    private var leadingBlanks: Int {
        guard let first = model.daysInMonth(of: month).first else { return 0 }
        // weekday：周日 = 1；周一排第一列
        return (calendar.component(.weekday, from: first) + 5) % 7
    }

    private func shift(_ delta: Int) {
        if let d = calendar.date(byAdding: .month, value: delta, to: month) { month = d }
    }

    private func day(_ date: Date) -> some View {
        let key = DateKey.key(for: date)
        let status = model.dailyStatus(for: key)
        let isToday = key == model.todayKey
        let isFuture = key > model.todayKey
        return Button {
            if isToday {
                model.openDaily()
            } else {
                model.dailySelectedDate = key
                model.refreshDailySelectionForDate()
                model.route = .daily
            }
        } label: {
            ZStack {
                switch status {
                case .completed:
                    Circle().fill(palette.accent)
                case .inProgress:
                    Circle().fill(palette.accentSoft)
                case .notStarted:
                    Circle().fill(.clear)
                }
                if isToday { Circle().stroke(palette.accent, lineWidth: 2) }
                Text("\(calendar.component(.day, from: date))")
                    .font(.system(.subheadline, design: .rounded).weight(isToday ? .bold : .medium))
                    .foregroundStyle(status == .completed ? palette.onAccent
                                     : (isFuture ? palette.textSecondary.opacity(0.4) : palette.textPrimary))
            }
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .frame(width: 34, height: 34)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isFuture)
        .accessibilityIdentifier(isToday ? "home_daily" : "calendar_\(key)")
        .accessibilityLabel("\(key) " + statusLabel(status))
    }

    private func statusLabel(_ s: DailyStatus) -> String {
        switch s {
        case .completed: return "已完成"
        case .inProgress: return "进行中"
        case .notStarted: return "未玩"
        }
    }
}
