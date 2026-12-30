//
//  MonthCalendarView.swift
//  SudokuGame / UI
//
//  首页整月日历：点日期选择难度、续玩或查看成绩。
//

import SwiftUI

struct MonthCalendarView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var scenePhase
    @State private var today = DateKey.key(for: DailyChallenge.now)
    let onSelectDay: (String) -> Void

    private var month: Date { model.dailyCalendarMonth }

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
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in refreshToday() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { refreshToday() }
        }
    }

    private func refreshToday() {
        let newDay = model.todayKey
        guard newDay != today else { return }
        if DateKey.key(for: month).prefix(7) == today.prefix(7) || month > DailyChallenge.now {
            model.dailyCalendarMonth = DailyChallenge.now
        }
        today = newDay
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
        let summary = Text("已完成 \(completed) 天").foregroundStyle(palette.textSecondary)
        let action = Button { onSelectDay(today) } label: {
            Text(todayAction)
                .fontWeight(.semibold)
                .foregroundStyle(palette.accent)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("home_today_action")
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                summary.fixedSize()
                Spacer(minLength: 0)
                action.fixedSize()
            }
            VStack(alignment: .leading, spacing: 4) {
                summary
                action
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.subheadline)
        .padding(.horizontal, 6)
    }

    private var todayAction: String {
        switch model.dailyStatus(for: today) {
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

    private var isCurrentMonth: Bool { calendar.isDate(month, equalTo: DailyChallenge.now, toGranularity: .month) }

    private func shift(_ delta: Int) {
        if let d = calendar.date(byAdding: .month, value: delta, to: month) { model.dailyCalendarMonth = d }
    }

    private func day(_ date: Date) -> some View {
        let key = DateKey.key(for: date)
        let status = model.dailyStatus(for: key)
        let isToday = key == today
        let isFuture = key > today
        return Button { onSelectDay(key) } label: {
            ZStack {
                Circle().fill(status == .completed ? palette.accentSoft : .clear)
                if isToday { Circle().strokeBorder(palette.accent, lineWidth: 1.5) }
                Text("\(calendar.component(.day, from: date))")
                    .font(.system(.subheadline, design: .rounded).weight(isToday ? .bold : .medium))
                    .foregroundStyle(isFuture ? palette.textSecondary.opacity(0.45) : palette.textPrimary)
                    .offset(y: status == .inProgress ? -2 : 0)
            }
            .overlay(alignment: .bottomTrailing) {
                if status == .completed {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(palette.accent)
                        .background(palette.surface, in: Circle())
                        .offset(x: 3, y: 2)
                }
            }
            .overlay(alignment: .bottom) {
                if status == .inProgress {
                    Circle().fill(palette.accent).frame(width: 4, height: 4).padding(.bottom, 4)
                }
            }
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .frame(maxWidth: 36, maxHeight: 36)
            .frame(maxWidth: .infinity, minHeight: 42)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isFuture)
        .accessibilityIdentifier(isToday ? "home_daily" : "calendar_\(key)")
        .accessibilityLabel("\(key) " + (isFuture ? "尚未开放" : statusLabel(status)))
    }

    private func statusLabel(_ s: DailyStatus) -> String {
        switch s {
        case .completed: return "已完成"
        case .inProgress: return "进行中"
        case .notStarted: return "未玩"
        }
    }
}
