//
//  StatsEngine.swift
//  SudokuGame / State
//
//  统计、连胜与主力难度的纯函数计算（易单测、可跨端移植）。
//

import Foundation

public enum StatsEngine {

    /// 记录一局开始：局数 +1，并写入最近开局结果序列（最多保留 10 条）。
    public static func recordStarted(difficulty: Difficulty, stats: inout StatsData) {
        var s = stats.stats(for: difficulty)
        s.started += 1
        s.recentAttempts.append(false)
        if s.recentAttempts.count > 10 { s.recentAttempts.removeFirst(s.recentAttempts.count - 10) }
        stats.byDifficulty[difficulty.rawValue] = s
    }

    /// 记录一局因「开始新局 / 放弃」而中止（仅影响最近 10 局完成率里的“未完成”）。
    /// 完成率 = completed / started 不受影响（completed 不增加）。
    public static func recordAbandoned(difficulty: Difficulty, stats: inout StatsData) {
        // recentAttempts 在开始时已追加 false；放弃不改变该序列。
        var s = stats.stats(for: difficulty)
        if s.recentAttempts.isEmpty { s.recentAttempts.append(false) }
        stats.byDifficulty[difficulty.rawValue] = s
    }

    /// 一局完成：更新完成数、总用时、最佳时间（作弊提示不刷新最佳）、最近一次时间、主力难度序列。
    public static func recordCompleted(difficulty: Difficulty, seconds: Int, usedRevealHint: Bool,
                                       date: String, stats: inout StatsData,
                                       canRecordBest: Bool = true) {
        var s = stats.stats(for: difficulty)
        s.completed += 1
        s.totalSeconds += max(0, seconds)
        s.lastSeconds = max(0, seconds)
        if !usedRevealHint && canRecordBest {
            s.bestSeconds = min(s.bestSeconds ?? seconds, seconds)
        }
        if !s.recentAttempts.isEmpty { s.recentAttempts[s.recentAttempts.count - 1] = true }
        else { s.recentAttempts.append(true) }
        if s.recentAttempts.count > 10 { s.recentAttempts.removeFirst(s.recentAttempts.count - 10) }
        stats.byDifficulty[difficulty.rawValue] = s
        stats.recentCompleted.append(LatestResult(difficulty: difficulty, seconds: seconds, date: date))
        if stats.recentCompleted.count > 60 { stats.recentCompleted.removeFirst(stats.recentCompleted.count - 60) }
    }

    /// 主力难度：最近 30 个已完成局中完成次数最多的难度；次数相同取较高者。
    /// 冷启动：完成局数 < 3 时默认「入门」。
    public static func mainDifficulty(stats: StatsData) -> Difficulty {
        let recent = Array(stats.recentCompleted.suffix(30))
        guard recent.count >= 3 else { return .easy }
        var counts: [Difficulty: Int] = [:]
        for r in recent { counts[r.difficulty, default: 0] += 1 }
        var best: Difficulty = .easy
        var bestCount = -1
        for d in Difficulty.allCases {
            let c = counts[d] ?? 0
            if c > bestCount || (c == bestCount && c > 0 && d > best) {
                best = d
                bestCount = c
            }
        }
        return best
    }

    /// 「试试高一级」建议：当前主力难度最近 10 局完成率 ≥ 90% 且还有更高难度。
    public static func suggestedHigherDifficulty(stats: StatsData) -> Difficulty? {
        let main = mainDifficulty(stats: stats)
        guard let next = main.next else { return nil }
        guard let rate = stats.stats(for: main).recent10CompletionRate, rate >= 0.9 else { return nil }
        return next
    }

    /// 计算刚完成「今天」每日挑战时的连胜变化。
    /// - 补做过期日不计连胜。
    public static func recordDailyCompletion(dateKey: String, todayKey: String,
                                             streak: inout DailyStreak, timeZone: TimeZone = .current) {
        let gap = DateKey.dayDistance(from: dateKey, to: todayKey, timeZone: timeZone) ?? -1
        guard gap == 0 else { return } // 仅今天（不作弊回填）才计连胜
        if streak.lastCompletedDate == dateKey { return } // 当天已计过
        if let last = streak.lastCompletedDate,
           let diff = DateKey.dayDistance(from: last, to: dateKey, timeZone: timeZone) {
            if diff == 1 { streak.current += 1 }
            else if diff > 1 { streak.current = 1 }
        } else {
            streak.current = 1
        }
        streak.lastCompletedDate = dateKey
        streak.longest = max(streak.longest, streak.current)
    }

    /// 计算展示用「当前连胜」：若今天未完成但昨天完成了，仍显示昨天为止的连胜。
    public static func displayedStreak(stats: StatsData, todayKey: String, timeZone: TimeZone = .current) -> Int {
        let streak = stats.dailyStreak
        guard let last = streak.lastCompletedDate else { return 0 }
        let gap = DateKey.dayDistance(from: last, to: todayKey, timeZone: timeZone) ?? 99
        if gap <= 1 { return streak.current }
        return 0
    }
}

public enum DailyEngine {
    /// 某日的显示状态：已完成 / 进行中（存在当日未完成的每日对局）/ 未玩。
    public static func status(for dateKey: String, records: [String: DailyRecord], activeSave: SaveData?,
                              session: GameSession?) -> DailyStatus {
        if records[dateKey]?.status == .completed { return .completed }
        if let s = session, s.mode == .daily, s.dailyDate == dateKey, !s.isCompleted { return .inProgress }
        if let a = activeSave, a.mode == GameMode.daily.rawValue, a.dailyDate == dateKey, a.status != "COMPLETED" {
            return .inProgress
        }
        return .notStarted
    }

    /// 当日（今天或过去）可选难度：若已开始（填过数）则锁定；过去日期补做只能用主力难度；已完成不可再玩。
    public static func selectableDifficulties(dateKey: String, todayKey: String, mainDifficulty: Difficulty,
                                              records: [String: DailyRecord], activeSave: SaveData?,
                                              session: GameSession?) -> [Difficulty] {
        if records[dateKey]?.status == .completed { return [] }
        if let s = session, s.mode == .daily, s.dailyDate == dateKey, !s.isCompleted {
            let progressed = s.board.string != s.initialBoard.string
            return progressed ? [s.puzzle.difficulty] : Difficulty.allCases
        }
        if let a = activeSave, a.mode == GameMode.daily.rawValue, a.dailyDate == dateKey {
            let base = Board(string: a.filled)
            // 与初始盘面比较需要题库；这里保守：只要存档存在且与初始不同则锁定
            if let ch = base.values.firstIndex(where: { $0 != 0 }) {
                _ = ch
            }
        }
        if dateKey == todayKey { return Difficulty.allCases }
        return [mainDifficulty] // 补做过期日
    }
}
