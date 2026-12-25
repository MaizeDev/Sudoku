//
//  ChristmasPages.swift
//  SudokuGame / UI / Christmas3D
//
//  圣诞主题的每日 / 日历 / 统计页（独立新视图，不改原 DailyView / CalendarView / StatsView）。
//  标识与原页面一致：daily_diff_*、daily_primary、calendar_<key>、stats_tab_*、stats_<id> 等。
//

import SwiftUI

// MARK: - 每日挑战 ChristmasDailyView

public struct ChristmasDailyView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    public init() {}

    private var animatesScene: Bool { model.animationsActive && !reduceMotion && scenePhase == .active }
    private var lowPower: Bool { ProcessInfo.processInfo.isLowPowerModeEnabled }

    public var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 14) {
                heroHeader
                statusCard
                difficultySection
                actionButton
                calendarLink
                if let sug = model.suggestedDifficulty { suggestionCard(sug) }
                rulesCard
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 110)
            .frame(maxWidth: 620).frame(maxWidth: .infinity)
        }
        .background { ChristmasSkyBackground(showsSnow: false, animates: false) }
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
    }

    // MARK: 顶部夜空 + 铃铛小场景 + 返回

    private var heroHeader: some View {
        let date = model.dailySelectedDate
        let isToday = date == model.todayKey
        return ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(LinearGradient(colors: [ClayInk.nightTop, ClayInk.nightMid, Color(hex: 0x7FA8F5)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(alignment: .topTrailing) {
                    ChristmasDailyBellScene(animates: animatesScene, lowPower: lowPower)
                        .frame(width: 104, height: 104)
                        .offset(x: 6, y: -4)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
                .overlay(alignment: .bottomLeading) {
                    // 少量静态星点
                    Canvas { context, size in
                        let pts: [(CGFloat, CGFloat, CGFloat)] = [(0.06, 0.2, 1.6), (0.18, 0.5, 1.2), (0.33, 0.16, 1.3), (0.5, 0.62, 1.1), (0.62, 0.22, 1.5), (0.72, 0.7, 1.2)]
                        for p in pts {
                            context.fill(Path(ellipseIn: CGRect(x: p.0 * size.width, y: p.1 * size.height, width: p.2, height: p.2)), with: .color(.white.opacity(0.65)))
                        }
                    }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Button { model.route = .home } label: {
                        ZStack {
                            Circle().fill(ClayInk.skyWall).frame(width: 36, height: 36).offset(y: 3)
                            Circle().fill(LinearGradient(colors: [ClayInk.skyLight, ClayInk.skyDeep], startPoint: .top, endPoint: .bottom)).frame(width: 36, height: 36)
                            Image(systemName: "chevron.left").font(.subheadline.weight(.black)).foregroundStyle(ClayInk.text)
                        }
                        .frame(width: 40, height: 40)
                        .contentShape(Circle())
                    }
                    .buttonStyle(ClayPressStyle(scale: 0.9))
                    .accessibilityIdentifier("nav_home")
                    .accessibilityLabel("首页")
                    Text(isToday ? "今天" : "补做")
                        .font(.caption.weight(.heavy))
                        .foregroundStyle(ClayInk.text)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Capsule().fill(ClayInk.apricot))
                }
                Text("每日挑战")
                    .font(.system(size: 30, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                Text(date)
                    .font(.system(.subheadline, design: .rounded).weight(.bold).monospacedDigit())
                    .foregroundStyle(.white)
            }
            .padding(16)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: 124)
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(.white.opacity(0.22), lineWidth: 1.2))
        .shadow(color: ClayInk.shadow.opacity(0.3), radius: 14, y: 9)
        .padding(.top, 6)
    }

    // MARK: 日期切换 + 状态卡

    private var statusCard: some View {
        let date = model.dailySelectedDate
        let isToday = date == model.todayKey
        let status = model.dailyStatus(for: date)
        let rec = model.dailyRecords[date]
        let streak = model.currentStreak
        return VStack(spacing: 12) {
            HStack(spacing: 10) {
                Text("切换日期").font(.caption.weight(.heavy)).foregroundStyle(ClayInk.textSecondary)
                Spacer()
                Button {
                    model.dailySelectedDate = DateKey.adding(days: -1, to: date)
                    model.refreshDailySelectionForDate()
                } label: {
                    Image(systemName: "chevron.left").font(.footnote.weight(.black)).foregroundStyle(ClayInk.text)
                        .frame(width: 34, height: 34)
                        .background {
                            ZStack {
                                Circle().fill(ClayInk.iceWall).offset(y: 2.5)
                                Circle().fill(LinearGradient(colors: [ClayInk.skyLight, ClayInk.skyDeep], startPoint: .top, endPoint: .bottom))
                            }
                        }
                }
                .buttonStyle(ClayPressStyle(scale: 0.9))
                .accessibilityLabel("前一天")
                Button("回到今天") {
                    model.dailySelectedDate = model.todayKey
                    model.refreshDailySelectionForDate()
                }
                .font(.caption.weight(.heavy))
                .foregroundStyle(isToday ? ClayInk.textSecondary : Color.white)
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background {
                    Capsule().fill(isToday ? ClayInk.ice : ClayInk.red)
                }
                .disabled(isToday)
                .accessibilityIdentifier("daily_today")
                Button {
                    model.dailySelectedDate = DateKey.adding(days: 1, to: date)
                    model.refreshDailySelectionForDate()
                } label: {
                    Image(systemName: "chevron.right").font(.footnote.weight(.black)).foregroundStyle(ClayInk.text)
                        .frame(width: 34, height: 34)
                        .background {
                            ZStack {
                                Circle().fill(ClayInk.iceWall).offset(y: 2.5)
                                Circle().fill(LinearGradient(colors: [ClayInk.skyLight, ClayInk.skyDeep], startPoint: .top, endPoint: .bottom))
                            }
                        }
                        .opacity(date < model.todayKey ? 1 : 0.3)
                }
                .buttonStyle(ClayPressStyle(scale: 0.9))
                .disabled(date >= model.todayKey)
                .accessibilityLabel("后一天")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(ClayInk.ice))

            HStack(spacing: 12) {
                ClayPastelBadge(systemName: status == .completed ? "checkmark.seal.fill" : (status == .inProgress ? "play.fill" : "bell.fill"),
                                fill: status == .completed ? ClayInk.mint : ClayInk.apricot, deep: status == .completed ? ClayInk.mintDeep : ClayInk.apricotDeep, size: 42,
                                iconColor: ClayInk.text)
                VStack(alignment: .leading, spacing: 3) {
                    Text(statusText(status))
                        .font(.system(.headline, design: .rounded).weight(.heavy))
                        .foregroundStyle(ClayInk.text)
                    if let rec {
                        Text("用时 \(TimeText.format(rec.seconds)) · 错误 \(rec.mistakes) · \(rec.difficulty.displayName)")
                            .font(.caption.weight(.semibold)).foregroundStyle(ClayInk.textSecondary)
                    } else {
                        Text("每天 5 道题，每个难度各一道 · 所有玩家同一题")
                            .font(.caption.weight(.semibold)).foregroundStyle(ClayInk.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 4)
                VStack(spacing: 1) {
                    HStack(spacing: 4) {
                        Image(systemName: "flame.fill").font(.subheadline).foregroundStyle(Color(hex: 0xD88A1C))
                        Text("\(streak)").font(.system(size: 26, weight: .heavy, design: .rounded)).foregroundStyle(ClayInk.accent)
                    }
                    Text("连续天数").font(.caption2.weight(.bold)).foregroundStyle(ClayInk.textSecondary)
                }
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(ClayInk.apricot.opacity(0.65)))
            }
        }
        .padding(14)
        .claySurface(radius: 26)
    }

    private func statusText(_ s: DailyStatus) -> String {
        switch s {
        case .completed: return "本日已完成"
        case .inProgress: return "本日进行中"
        case .notStarted: return "本日未开始"
        }
    }

    // MARK: 难度选择（粉彩）

    private var difficultySection: some View {
        let date = model.dailySelectedDate
        let locked = model.dailyLockedDifficulty(dateKey: date)
        let isPast = date < model.todayKey
        let main = model.mainDifficulty
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Text("选择难度").font(.system(.headline, design: .rounded).weight(.heavy)).foregroundStyle(ClayInk.text)
                Spacer()
                if isPast {
                    Text("过期日仅主力难度：\(main.displayName)").font(.caption.weight(.semibold)).foregroundStyle(ClayInk.textSecondary)
                } else if locked != nil {
                    Text("已开始，难度已锁定").font(.caption.weight(.heavy)).foregroundStyle(ClayInk.goldInk)
                } else {
                    Text("默认主力难度：\(main.displayName)").font(.caption.weight(.semibold)).foregroundStyle(ClayInk.textSecondary)
                }
            }
            VStack(spacing: 8) {
                ForEach(Difficulty.allCases, id: \.self) { d in
                    let selected = model.dailySelectedDifficulty == d
                    let allowed = locked == nil && (date == model.todayKey || d == main)
                    Button {
                        guard allowed else { return }
                        model.dailySelectedDifficulty = d
                    } label: {
                        HStack(spacing: 10) {
                            ClayPastelBadge(systemName: d.symbolName, fill: d.clayPastel, deep: d.clayPastelDeep, size: 32, iconColor: ClayInk.text)
                            VStack(alignment: .leading, spacing: 1) {
                                HStack(spacing: 6) {
                                    Text(d.displayName).font(.system(.subheadline, design: .rounded).weight(.heavy)).foregroundStyle(ClayInk.text)
                                    if d == main {
                                        Text("主力").font(.caption2.weight(.black)).foregroundStyle(.white)
                                            .padding(.horizontal, 6).padding(.vertical, 2)
                                            .background(Capsule().fill(ClayInk.red))
                                    }
                                }
                                Text(d.subtitle).font(.caption2.weight(.medium)).foregroundStyle(ClayInk.textSecondary).lineLimit(1)
                            }
                            Spacer(minLength: 4)
                            Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                                .font(.headline)
                                .foregroundStyle(selected ? ClayInk.red : ClayInk.textSecondary.opacity(0.35))
                        }
                        .padding(.horizontal, 10)
                        .frame(height: 50)
                        .background {
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .fill(selected ? d.clayPastel : ClayInk.ice.opacity(0.8))
                        }
                        .overlay {
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .strokeBorder(selected ? ClayInk.text.opacity(0.55) : Color.white.opacity(0.7), lineWidth: selected ? 1.6 : 1)
                        }
                        .opacity(allowed ? 1 : 0.45)
                    }
                    .buttonStyle(ClayPressStyle(scale: 0.97, enabled: allowed))
                    .disabled(!allowed)
                    .accessibilityIdentifier("daily_diff_\(d.rawValue)")
                }
            }
        }
        .padding(14)
        .claySurface(radius: 26)
    }

    // MARK: 主按钮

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
            HStack(spacing: 8) {
                Image(systemName: status == .completed ? "checkmark.seal.fill" : "play.fill").font(.headline.weight(.black))
                Text(title).font(.system(.headline, design: .rounded).weight(.heavy))
            }
            .foregroundStyle(status == .completed ? ClayInk.textSecondary : .white)
            .frame(maxWidth: .infinity)
            .frame(height: 54)
            .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .claySurface(radius: 24, tint: status == .completed ? ClayInk.ice : nil, prominent: status != .completed)
        }
        .buttonStyle(ClayPressStyle(enabled: status != .completed))
        .disabled(status == .completed)
        .accessibilityIdentifier("daily_primary")
    }

    private func suggestionCard(_ suggestion: Difficulty) -> some View {
        HStack(spacing: 10) {
            ClayPastelBadge(systemName: "arrow.up.right", fill: ClayInk.mint, deep: ClayInk.mintDeep, size: 30, iconColor: ClayInk.text)
            Text("最近 10 局完成率 ≥ 90%，可以试试「\(suggestion.displayName)」了。")
                .font(.subheadline.weight(.semibold)).foregroundStyle(ClayInk.text)
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .claySurface(radius: 22, tint: ClayInk.mint)
    }

    private var calendarLink: some View {
        Button { model.route = .calendar } label: {
            HStack(spacing: 10) {
                ClayPastelBadge(systemName: "calendar", fill: ClayInk.skyPastel, deep: Color(hex: 0x2E7BD6), size: 32, iconColor: ClayInk.text)
                Text("查看日历与完成度").font(.system(.subheadline, design: .rounded).weight(.heavy)).foregroundStyle(ClayInk.text)
                Spacer()
                Image(systemName: "chevron.right").font(.footnote.weight(.black)).foregroundStyle(ClayInk.textSecondary)
            }
            .padding(.horizontal, 12)
            .frame(height: 56)
            .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .claySurface(radius: 22)
        }
        .buttonStyle(ClayPressStyle(scale: 0.97))
    }

    private var rulesCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                ClayPastelBadge(systemName: "questionmark", fill: ClayInk.apricot, deep: ClayInk.apricotDeep, size: 26, iconColor: ClayInk.text)
                Text("规则").font(.system(.subheadline, design: .rounded).weight(.heavy)).foregroundStyle(ClayInk.text)
            }
            Group {
                Text("· 每天 5 道题（每个难度各一道），题目由「日期 + 难度」确定，离线可用。")
                Text("· 同难度所有玩家同一题，各端一致。")
                Text("· 一旦开始（填过数），当天该难度锁定；开始前可随意切换。")
                Text("· 每日只计一次完成：任一难度完成即点亮当天，连胜按天计算。")
                Text("· 补做过期日允许，用当前主力难度，计入完成度，但不计连胜。")
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(ClayInk.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .claySurface(radius: 24, tint: ClayInk.ice)
    }
}

// MARK: - 日历 ChristmasCalendarView

public struct ChristmasCalendarView: View {
    @EnvironmentObject private var model: AppModel
    @State private var month: Date = Date()

    public init() {}

    private let weekdaySymbols = ["日", "一", "二", "三", "四", "五", "六"]

    public var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 14) {
                monthHeader
                summaryCard
                gridCard
                legend
                if let rec = model.dailyRecords[model.todayKey], rec.status == .completed {
                    todayRecord(rec)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 110)
            .frame(maxWidth: 620).frame(maxWidth: .infinity)
        }
        .background { ChristmasSkyBackground(showsSnow: false, animates: false) }
        .onAppear { month = Date() }
    }

    private var monthTitle: String {
        let cal = Calendar(identifier: .gregorian)
        let c = cal.dateComponents([.year, .month], from: month)
        return "\(c.year ?? 0) 年 \(c.month ?? 0) 月"
    }

    private var monthHeader: some View {
        HStack(spacing: 12) {
            ClayCircleButton(systemName: "chevron.left", id: "calendar_prev", label: "上个月") { shiftMonth(-1) }
            Spacer()
            Text(monthTitle)
                .font(.system(size: 24, weight: .heavy, design: .rounded))
                .foregroundStyle(.white)
            Spacer()
            ClayCircleButton(systemName: "chevron.right", id: "calendar_next", label: "下个月") { shiftMonth(1) }
        }
        .padding(.top, 8)
    }

    private func shiftMonth(_ delta: Int) {
        guard let m = Calendar(identifier: .gregorian).date(byAdding: .month, value: delta, to: month) else { return }
        month = m
    }

    private var days: [Date] { model.daysInMonth(of: month) }

    private var summaryCard: some View {
        let done = model.completionCountInMonth(month, records: model.dailyRecords)
        let total = days.count
        let ratio = total > 0 ? Double(done) / Double(total) : 0
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("本月完成度").font(.caption.weight(.bold)).foregroundStyle(ClayInk.textSecondary)
                    Text("已完成 \(done) / \(total)").font(.system(size: 24, weight: .heavy, design: .rounded)).foregroundStyle(ClayInk.text)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("连续天数").font(.caption.weight(.bold)).foregroundStyle(ClayInk.textSecondary)
                    HStack(spacing: 4) {
                        Image(systemName: "flame.fill").foregroundStyle(Color(hex: 0xD88A1C))
                        Text("\(model.currentStreak) 天").font(.system(size: 22, weight: .heavy, design: .rounded)).foregroundStyle(ClayInk.accent)
                    }
                }
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(ClayInk.iceDeep)
                    Capsule()
                        .fill(LinearGradient(colors: [Color(hex: 0xFF8A9E), ClayInk.red, Color(hex: 0x3FBF8E)], startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(10, geo.size.width * CGFloat(min(1, max(0, ratio)))))
                }
            }
            .frame(height: 10)
            Text("最长连胜 \(model.stats.dailyStreak.longest) 天 · 本月完成日不含未来日期")
                .font(.caption2.weight(.semibold)).foregroundStyle(ClayInk.textSecondary)
        }
        .padding(14)
        .claySurface(radius: 26)
    }

    private var gridCard: some View {
        let cal = Calendar(identifier: .gregorian)
        let first = days.first ?? Date()
        let firstWeekday = cal.component(.weekday, from: first) - 1
        let leading = Array(repeating: nil as Date?, count: firstWeekday) + days.map { Optional($0) }
        let rows = stride(from: 0, to: leading.count, by: 7).map { Array(leading[$0..<min($0 + 7, leading.count)]) }
        return VStack(spacing: 4) {
            HStack(spacing: 4) {
                ForEach(weekdaySymbols, id: \.self) { w in
                    Text(w).font(.caption.weight(.heavy)).foregroundStyle(ClayInk.textSecondary)
                        .frame(maxWidth: .infinity)
                }
            }
            ForEach(Array(rows.enumerated()), id: \.offset) { _, week in
                HStack(spacing: 4) {
                    ForEach(Array(week.enumerated()), id: \.offset) { _, date in
                        if let date {
                            dayCell(date)
                        } else {
                            Color.clear.frame(height: 52).frame(maxWidth: .infinity)
                        }
                    }
                    if week.count < 7 {
                        ForEach(0..<(7 - week.count), id: \.self) { _ in
                            Color.clear.frame(height: 52).frame(maxWidth: .infinity)
                        }
                    }
                }
            }
        }
        .padding(12)
        .claySurface(radius: 26)
    }

    private func dayCell(_ date: Date) -> some View {
        let key = DateKey.key(for: date)
        let status = model.dailyStatus(for: key)
        let isToday = key == model.todayKey
        let isFuture = key > model.todayKey
        let day = Calendar(identifier: .gregorian).component(.day, from: date)
        let seconds = model.dailyPlayedSeconds(for: key)
        let top: Color = {
            if isFuture { return ClayInk.ice.opacity(0.55) }
            switch status {
            case .completed: return Color(hex: 0xE8435F)
            case .inProgress: return Color(hex: 0xFFE9BE)
            case .notStarted: return ClayInk.ice
            }
        }()
        let deep: Color = {
            if isFuture { return ClayInk.ice.opacity(0.6) }
            switch status {
            case .completed: return ClayInk.red
            case .inProgress: return ClayInk.apricot
            case .notStarted: return Color(hex: 0xD3E2F7)
            }
        }()
        let ink: Color = {
            if isFuture { return ClayInk.textSecondary.opacity(0.35) }
            if status == .completed { return .white }
            return ClayInk.text
        }()
        return Button {
            guard !isFuture else { return }
            model.dailySelectedDate = key
            model.refreshDailySelectionForDate()
            model.route = .daily
        } label: {
            VStack(spacing: 0) {
                Text("\(day)")
                    .font(.system(size: 15, weight: status == .completed || isToday ? .heavy : .bold, design: .rounded))
                    .foregroundStyle(ink)
                if status == .completed {
                    Text(seconds > 0 ? TimeText.format(seconds) : "完成")
                        .font(.system(size: 8.5, weight: .heavy))
                        .foregroundStyle(.white)
                        .lineLimit(1).minimumScaleFactor(0.6)
                } else if status == .inProgress {
                    Circle().fill(Color(hex: 0xD88A1C)).frame(width: 6, height: 6)
                } else {
                    Circle().fill(Color.clear).frame(width: 6, height: 6)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 52)
            .background {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(isFuture ? Color.clear : (status == .completed ? ClayInk.redWall : Color(hex: 0xAFC4E0)))
                        .offset(y: isFuture ? 0 : 3)
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(LinearGradient(colors: [top, deep], startPoint: .topLeading, endPoint: .bottomTrailing))
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(isToday ? Color(hex: 0xFFB62E) : Color.white.opacity(isFuture ? 0.3 : 0.7), lineWidth: isToday ? 2.2 : 1)
                }
            }
            .overlay(alignment: .topTrailing) {
                if status == .completed {
                    Image(systemName: "star.fill")
                        .font(.system(size: 7))
                        .foregroundStyle(Color(hex: 0xFFD45A))
                        .padding(3)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(ClayPressStyle(scale: 0.94, enabled: !isFuture))
        .disabled(isFuture)
        .accessibilityIdentifier("calendar_\(key)")
        .accessibilityLabel("\(key) \(statusLabel(status))" + (isFuture ? " 未来" : ""))
    }

    private func statusLabel(_ s: DailyStatus) -> String {
        switch s {
        case .completed: return "已完成"
        case .inProgress: return "进行中"
        case .notStarted: return "未开始"
        }
    }

    private var legend: some View {
        HStack(spacing: 14) {
            legendItem(Color(hex: 0xE8435F), "已完成")
            legendItem(Color(hex: 0xFFE0A8), "进行中")
            legendItem(ClayInk.ice, "未玩")
            HStack(spacing: 4) {
                RoundedRectangle(cornerRadius: 3).strokeBorder(Color(hex: 0xFFB62E), lineWidth: 2).frame(width: 12, height: 12)
                Text("今天").font(.caption2.weight(.bold)).foregroundStyle(.white)
            }
            Text("未来不可点").font(.caption2.weight(.semibold)).foregroundStyle(.white.opacity(0.75))
        }
    }

    private func legendItem(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 3).fill(color).frame(width: 12, height: 12)
            Text(text).font(.caption2.weight(.bold)).foregroundStyle(.white)
        }
    }

    private func todayRecord(_ rec: DailyRecord) -> some View {
        HStack(spacing: 10) {
            ClayPastelBadge(systemName: "checkmark.seal.fill", fill: ClayInk.mint, deep: ClayInk.mintDeep, size: 34, iconColor: ClayInk.text)
            VStack(alignment: .leading, spacing: 1) {
                Text("今日已完成 · \(rec.difficulty.displayName)").font(.system(.subheadline, design: .rounded).weight(.heavy)).foregroundStyle(ClayInk.text)
                Text("用时 \(TimeText.format(rec.seconds)) · 错误 \(rec.mistakes)").font(.caption.weight(.semibold)).foregroundStyle(ClayInk.textSecondary)
            }
            Spacer()
        }
        .padding(12)
        .frame(maxWidth: .infinity)
        .claySurface(radius: 22)
    }
}

// MARK: - 统计 ChristmasStatsView

public struct ChristmasStatsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var selected: Difficulty? = nil

    public init() {}

    public var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 14) {
                header
                picker
                summaryCard
                detailGrid
                recentCard
                calibrationCard
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 110)
            .frame(maxWidth: 640).frame(maxWidth: .infinity)
        }
        .background { ChristmasSkyBackground(showsSnow: false, animates: false) }
    }

    private var header: some View {
        HStack(spacing: 10) {
            ClayPastelBadge(systemName: "chart.bar.fill", fill: ClayInk.apricot, deep: ClayInk.apricotDeep, size: 38, iconColor: ClayInk.text)
            Text("统计").font(.system(size: 32, weight: .heavy, design: .rounded)).foregroundStyle(.white)
            Spacer()
            HStack(spacing: 4) {
                ClayStarGlyph(color: Color(hex: 0xFFC83D)).font(.footnote)
                Text("个人记录").font(.caption.weight(.heavy)).foregroundStyle(.white)
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(Capsule().fill(.white.opacity(0.16)))
        }
        .padding(.top, 10)
    }

    private var picker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip(nil, "全部")
                ForEach(Difficulty.allCases, id: \.self) { d in chip(d, d.displayName) }
            }
            .padding(.vertical, 3)
        }
    }

    private func chip(_ d: Difficulty?, _ title: String) -> some View {
        let active = selected == d
        return Button { selected = d } label: {
            Text(title)
                .font(.system(.subheadline, design: .rounded).weight(.heavy))
                .padding(.horizontal, 14).padding(.vertical, 8)
                .foregroundStyle(active ? Color.white : ClayInk.text)
                .background {
                    ZStack {
                        Capsule().fill(active ? ClayInk.redWall : ClayInk.iceWall.opacity(0.9)).offset(y: 3)
                        Capsule().fill(LinearGradient(colors: active ? [Color(hex: 0xF05471), ClayInk.red] : [ClayInk.iceLight, ClayInk.ice],
                                                      startPoint: .top, endPoint: .bottom))
                        Capsule().strokeBorder(.white.opacity(0.75), lineWidth: 1)
                    }
                }
        }
        .buttonStyle(ClayPressStyle(scale: 0.95))
        .accessibilityIdentifier("stats_tab_\(d?.rawValue ?? "ALL")")
    }

    private var current: DifficultyStats { model.statsFor(selected) }

    private var summaryCard: some View {
        let s = current
        let title = selected?.displayName ?? "全部难度"
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(title).font(.system(.headline, design: .rounded).weight(.heavy)).foregroundStyle(ClayInk.text)
                Spacer()
                if s.started > 0 {
                    Text("完成率 \(Int((s.completionRate * 100).rounded()))%")
                        .font(.caption.weight(.heavy)).foregroundStyle(.white)
                        .padding(.horizontal, 9).padding(.vertical, 4)
                        .background(Capsule().fill(ClayInk.red))
                }
                ClayStarGlyph(color: Color(hex: 0xFFC83D)).font(.subheadline)
            }
            let bestText = s.bestSeconds.map { TimeText.format($0) } ?? "--:--"
            let avgText = s.averageSeconds.map { TimeText.format($0) } ?? "--:--"
            let lastText = s.lastSeconds.map { TimeText.format($0) } ?? "--:--"
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                metric("最佳时间", bestText, "trophy.fill", Color(hex: 0xD88A1C), "best")
                metric("平均时间", avgText, "clock.fill", ClayInk.red, "average")
                metric("完成 / 开始", "\(s.completed) / \(s.started)", "checkmark.circle.fill", Color(hex: 0x1F8F5F), "completed")
                metric("最近一次", lastText, "arrow.clockwise.circle.fill", ClayInk.textSecondary, "last")
            }
            Text("平均时间仅统计完成局，不含暂停时间；使用 3 级提示的局不刷新最佳。")
                .font(.caption2.weight(.semibold)).foregroundStyle(ClayInk.textSecondary)
        }
        .padding(14)
        .claySurface(radius: 26)
    }

    private func metric(_ title: String, _ value: String, _ symbol: String, _ color: Color, _ id: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                Image(systemName: symbol).font(.caption.weight(.bold)).foregroundStyle(color)
                Text(title).font(.caption.weight(.bold)).foregroundStyle(ClayInk.textSecondary)
            }
            Text(value)
                .font(.system(size: 21, weight: .heavy, design: .rounded).monospacedDigit())
                .foregroundStyle(ClayInk.text)
                .lineLimit(1).minimumScaleFactor(0.7)
                .accessibilityIdentifier("stats_\(id)")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background {
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous).fill(ClayInk.iceWall.opacity(0.8)).offset(y: 3)
                RoundedRectangle(cornerRadius: 16, style: .continuous).fill(LinearGradient(colors: [ClayInk.iceLight, ClayInk.ice, ClayInk.iceDeep], startPoint: .topLeading, endPoint: .bottomTrailing))
            }
        }
    }

    private var detailGrid: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(selected == nil ? "各难度概览" : "明细").font(.system(.headline, design: .rounded).weight(.heavy)).foregroundStyle(ClayInk.text)
            if selected == nil {
                ForEach(Difficulty.allCases, id: \.self) { d in
                    let st = model.stats.stats(for: d)
                    HStack(spacing: 10) {
                        ClayPastelBadge(systemName: d.symbolName, fill: d.clayPastel, deep: d.clayPastelDeep, size: 28, iconColor: ClayInk.text)
                        Text(d.displayName).font(.system(.subheadline, design: .rounded).weight(.heavy)).foregroundStyle(ClayInk.text)
                        Spacer()
                        Text("完成 \(st.completed) / \(st.started)").font(.caption.weight(.bold)).foregroundStyle(ClayInk.textSecondary)
                        Text(st.bestSeconds.map { TimeText.format($0) } ?? "--:--")
                            .font(.subheadline.weight(.heavy).monospacedDigit()).foregroundStyle(ClayInk.text).frame(width: 62, alignment: .trailing)
                    }
                    .padding(.vertical, 4)
                }
            } else {
                row("开始局数", "\(current.started)")
                row("完成局数", "\(current.completed)")
                row("完成率", current.started > 0 ? "\(Int((current.completionRate * 100).rounded()))%" : "--")
                row("完成总用时", TimeText.format(current.totalSeconds))
                row("平均完成时间", current.averageSeconds.map { TimeText.format($0) } ?? "--:--")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .claySurface(radius: 26)
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(ClayInk.textSecondary)
            Spacer()
            Text(value).font(.subheadline.weight(.heavy)).foregroundStyle(ClayInk.text)
        }
        .padding(.vertical, 4)
    }

    private var recentCard: some View {
        let recent = Array(model.stats.recentCompleted.reversed().prefix(8))
        return VStack(alignment: .leading, spacing: 8) {
            Text("最近完成").font(.system(.headline, design: .rounded).weight(.heavy)).foregroundStyle(ClayInk.text)
            if recent.isEmpty {
                Text("还没有完成记录，开始第一局吧。").font(.caption.weight(.semibold)).foregroundStyle(ClayInk.textSecondary)
            } else {
                ForEach(Array(recent.enumerated()), id: \.offset) { _, r in
                    HStack(spacing: 8) {
                        Image(systemName: r.difficulty.symbolName).font(.caption.weight(.bold)).foregroundStyle(ClayInk.red)
                            .frame(width: 22, height: 22)
                            .background(Circle().fill(ClayInk.red.opacity(0.12)))
                        Text(r.difficulty.displayName).font(.subheadline.weight(.semibold)).foregroundStyle(ClayInk.text)
                        Spacer()
                        Text(r.date).font(.caption.weight(.semibold).monospacedDigit()).foregroundStyle(ClayInk.textSecondary)
                        Text(TimeText.format(r.seconds)).font(.subheadline.weight(.heavy).monospacedDigit()).foregroundStyle(ClayInk.text)
                            .frame(width: 58, alignment: .trailing)
                    }
                }
            }
            Divider().overlay(ClayInk.iceWall)
            HStack {
                Label("当前主力难度", systemImage: "scope").font(.caption.weight(.bold)).foregroundStyle(ClayInk.textSecondary)
                Spacer()
                Text(model.mainDifficulty.displayName)
                    .font(.caption.weight(.heavy)).foregroundStyle(.white)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Capsule().fill(ClayInk.red))
            }
            Text("主力难度 = 最近 30 个已完成局中完成次数最多的难度（并列取较高者）；完成不足 3 局默认入门。")
                .font(.caption2.weight(.semibold)).foregroundStyle(ClayInk.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .claySurface(radius: 26)
    }

    private var calibrationCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("技巧权重（初始值）").font(.system(.subheadline, design: .rounded).weight(.heavy)).foregroundStyle(ClayInk.text)
            ForEach(Difficulty.allCases, id: \.self) { d in
                let techs = Technique.allCases.filter { Difficulty.band(forTechnique: $0) == d }
                HStack(alignment: .top, spacing: 8) {
                    Text(d.displayName).font(.caption.weight(.heavy)).foregroundStyle(ClayInk.red).frame(width: 34, alignment: .leading)
                    Text(techs.map { "\($0.displayName)(\($0.weight))" }.joined(separator: "、"))
                        .font(.caption2.weight(.medium)).foregroundStyle(ClayInk.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Text("评分 = Σ(每步技巧权重) + 最高技巧权重。")
                .font(.caption2.weight(.semibold)).foregroundStyle(ClayInk.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .claySurface(radius: 24, tint: ClayInk.ice)
    }
}
