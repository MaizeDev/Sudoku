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
        let dates = model.daysInMonth(of: month)
        // 周一排第一列，系统 weekday 从周日 = 1 开始。
        let leadingBlanks = dates.first.map { (calendar.component(.weekday, from: $0) + 5) % 7 } ?? 0
        VStack(spacing: 16) {
            heading
            VStack(spacing: 10) {
                header
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 2) {
                    ForEach(["一", "二", "三", "四", "五", "六", "日"], id: \.self) { weekday in
                        Text(weekday)
                            .font(.caption.weight(.medium))
                            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                            .foregroundStyle(palette.textSecondary)
                            .padding(.bottom, 6)
                    }
                    ForEach(0..<leadingBlanks, id: \.self) { _ in
                        Color.clear.frame(height: 42)
                    }
                    ForEach(dates, id: \.self) { day($0) }
                }
                Divider()
                footer(dates)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(palette.surface, in: RoundedRectangle(cornerRadius: 28))
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var heading: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                                                  : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            Text("每日挑战")
                .font(.largeTitle.bold())
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: 5) {
                Image(systemName: "flame.fill").foregroundStyle(palette.hint)
                Text("连续 \(model.currentStreak) 天").font(.subheadline.weight(.semibold))
            }
            .accessibilityElement(children: .combine)
        }
        .padding(.horizontal, 4)
    }

    private var header: some View {
        let c = calendar.dateComponents([.year, .month], from: month)
        return HStack(spacing: 0) {
            Text("\(String(c.year ?? 0)) 年 \(c.month ?? 0) 月")
                .font(.system(.title3, design: .rounded).bold())
                .padding(.leading, 6)
            Spacer(minLength: 4)
            arrow("chevron.left", "上个月", enabled: true) { shift(-1) }
            arrow("chevron.right", "下个月", enabled: !isCurrentMonth) { shift(1) }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private func footer(_ dates: [Date]) -> some View {
        let completed = dates.count { model.dailyStatus(for: DateKey.key(for: $0)) == .completed }
        let layout = typeSize >= .xxLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                                         : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            Text("已完成 \(completed) 天")
                .foregroundStyle(palette.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button { model.openDaily() } label: {
                HStack(spacing: 6) {
                    Text(todayAction)
                    Image(systemName: "chevron.right").font(.caption.bold())
                }
                .fontWeight(.semibold)
                .foregroundStyle(palette.accent)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("home_today_action")
        }
        .font(.subheadline)
        .padding(.horizontal, 6)
    }

    private var todayAction: String {
        switch model.dailyStatus(for: model.todayKey) {
        case .notStarted: return "开始今日挑战"
        case .inProgress: return "继续今日挑战"
        case .completed: return "查看今日成绩"
        }
    }

    private func arrow(_ symbol: String, _ label: String, enabled: Bool,
                       action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.subheadline.weight(.semibold))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(palette.accent)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.3)
        .accessibilityLabel(label)
    }

    private var isCurrentMonth: Bool { calendar.isDate(month, equalTo: Date(), toGranularity: .month) }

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
            .frame(maxWidth: 36, maxHeight: 36)
            .frame(maxWidth: .infinity, minHeight: 42)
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
