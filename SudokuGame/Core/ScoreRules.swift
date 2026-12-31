//
//  ScoreRules.swift
//  SudokuGame / Core
//
//  玩家得分。完全由当前局面推导，撤销重填刷不出分，也不需要额外存档。
//
//  每填对一格 10，每完成一个行 / 列 / 宫 50，填错 -20，提示 -40；
//  通关另加时间奖励（比标准用时每快 1 秒 +1）和零失误奖励 200；最后乘难度系数。
//

import Foundation

public struct ScoreLine: Equatable, Sendable, Identifiable {
    public var title: String
    public var points: Int
    public var id: String { title }
}

public enum ScoreRules {
    public static func multiplier(_ d: Difficulty) -> Double {
        switch d {
        case .easy: return 1
        case .medium: return 1.5
        case .hard: return 2
        case .expert: return 3
        case .extreme: return 4
        }
    }

    static func parSeconds(_ d: Difficulty) -> Int {
        switch d {
        case .easy: return 600
        case .medium: return 900
        case .hard: return 1500
        case .expert: return 2100
        case .extreme: return 2700
        }
    }

    /// `finished` 为 true 时计入通关奖励。返回的各项已乘难度系数。
    public static func breakdown(difficulty: Difficulty, initial: Board, current: Board, solution: Board,
                                 mistakes: Int, hints: Int, seconds: Int, finished: Bool) -> [ScoreLine] {
        var filled = 0
        for c in 0..<81 where initial.values[c] == 0 && current.values[c] != 0 && current.values[c] == solution.values[c] {
            filled += 1
        }
        var units = 0
        for unit in SudokuConstants.units where unit.allSatisfy({ current.values[$0] == solution.values[$0] }) {
            if unit.contains(where: { initial.values[$0] == 0 }) { units += 1 }
        }
        let k = multiplier(difficulty)
        func line(_ title: String, _ raw: Int) -> ScoreLine {
            ScoreLine(title: title, points: Int((Double(raw) * k).rounded()))
        }
        var lines = [line("填数", filled * 10), line("行列宫", units * 50)]
        if mistakes > 0 { lines.append(line("失误", -mistakes * 20)) }
        if hints > 0 { lines.append(line("提示", -hints * 40)) }
        if finished {
            lines.append(line("时间奖励", max(0, parSeconds(difficulty) - seconds)))
            if mistakes == 0 && hints == 0 { lines.append(line("零失误", 200)) }
        }
        return lines
    }

    public static func total(_ lines: [ScoreLine]) -> Int {
        max(0, lines.reduce(0) { $0 + $1.points })
    }
}
