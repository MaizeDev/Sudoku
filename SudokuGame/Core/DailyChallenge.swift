//
//  DailyChallenge.swift
//  SudokuGame / Core
//

import Foundation

/// 日期字符串工具：YYYY-MM-DD（本地日历）。
public enum DateKey {
    public static func formatter(timeZone: TimeZone = .current) -> DateFormatter {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = timeZone
        f.dateFormat = "yyyy-MM-dd"
        return f
    }

    public static func key(for date: Date, timeZone: TimeZone = .current) -> String {
        formatter(timeZone: timeZone).string(from: date)
    }

    public static func date(from key: String, timeZone: TimeZone = .current) -> Date? {
        formatter(timeZone: timeZone).date(from: key)
    }

    public static func adding(days: Int, to key: String, timeZone: TimeZone = .current) -> String {
        guard let d = date(from: key, timeZone: timeZone) else { return key }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        let next = cal.date(byAdding: .day, value: days, to: d) ?? d
        return self.key(for: next, timeZone: timeZone)
    }

    public static func dayDistance(from a: String, to b: String, timeZone: TimeZone = .current) -> Int? {
        guard let da = date(from: a, timeZone: timeZone), let db = date(from: b, timeZone: timeZone) else { return nil }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        return cal.dateComponents([.day], from: cal.startOfDay(for: da), to: cal.startOfDay(for: db)).day
    }
}

/// 每日挑战题目选取：仅由「日期 + 难度」确定（从内置题库按固定算法取题）。
/// 纯函数：Swift 与 TS 可各移植 `pickIndex` 得到同一题。
public enum DailyChallenge {
    /// 只用于日历和结算日期，不作为对局计时或写盘节流的时钟。
    static var now: Date {
        #if DEBUG
        if let fixedDay = uiTestDay { return fixedDay }
        #endif
        return Date()
    }

    #if DEBUG
    private static let uiTestDay = ProcessInfo.processInfo.environment["SUDOKU_UITEST"] == "1"
        ? DateKey.date(from: "2026-12-16") : nil
    #endif

    /// FNV-1a 64 位哈希（跨端可一致复现）。
    public static func fnv1a(_ string: String) -> UInt64 {
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in string.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100000001b3
        }
        return hash
    }

    public static func pickIndex(dateKey: String, difficulty: Difficulty, count: Int, salt: String = "sudoku-daily-v1") -> Int {
        guard count > 0 else { return 0 }
        let seed = fnv1a("\(salt)|\(dateKey)|\(difficulty.rawValue)")
        // SplitMix64 一步混合，避免相邻日期落入同一段
        var z = seed &+ 0x9E3779B97F4A7C15
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        z = z ^ (z >> 31)
        return Int(z % UInt64(count))
    }

    /// 从题库为某日某难度选取题目（同难度所有玩家同一题）。
    public static func puzzle(for dateKey: String, difficulty: Difficulty, in bank: [Puzzle]) -> Puzzle? {
        // 旧日期保留原题。新日程以固定起点轮换，每轮遍历全部题面才重复。
        let epoch = "2026-12-27"
        let pool = bank.filter {
            let added = $0.puzzleId.hasPrefix("expert_002_") || $0.puzzleId.hasPrefix("extreme_002_")
            return $0.difficulty == difficulty && (dateKey >= epoch || !added)
        }.sorted { $0.puzzleId < $1.puzzleId }
        guard !pool.isEmpty else { return nil }
        if dateKey >= epoch, let day = DateKey.dayDistance(from: epoch, to: dateKey, timeZone: .gmt) {
            var cycle = pool
            var rng = SudokuGenerator.RNG(seed: fnv1a("daily-v2|\(difficulty.rawValue)"))
            rng.shuffle(&cycle)
            return cycle[day % cycle.count]
        }
        let index = pickIndex(dateKey: dateKey, difficulty: difficulty, count: pool.count)
        return pool[index]
    }
}
