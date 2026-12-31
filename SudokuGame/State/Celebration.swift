//
//  Celebration.swift
//  SudokuGame / State
//
//  一次性棋盘动效：完成行 / 列 / 宫时从落子格向外扩散；填错时闪红。
//

import Foundation

public struct Celebration: Equatable, Sendable {
    public var id = UUID()
    /// 参与波纹的格子 -> 延迟（秒）。
    public var wave: [Int: Double] = [:]
    public var wrongCell: Int? = nil

    /// 最后一格：按直线距离扩散，起点在边角或中心时总时长保持一致。
    static func fullBoard(from origin: Int) -> Celebration {
        let distances = (0..<81).map { cell in
            hypot(Double(cell / 9 - origin / 9), Double(cell % 9 - origin % 9))
        }
        let farthest = distances.max() ?? 1
        var result = Celebration()
        for (cell, distance) in distances.enumerated() {
            result.wave[cell] = 0.68 * distance / farthest
        }
        return result
    }

    /// 落子后刚好全部填对的行 / 列 / 宫，以及刚好填齐的数字；没有则返回 nil。
    static func completion(at cell: Int, board: Board, solution: Board, completedDigits: Set<Int>) -> Celebration? {
        var wave: [Int: Double] = [:]
        func add(_ c: Int) {
            let distance = max(abs(c / 9 - cell / 9), abs(c % 9 - cell % 9))
            wave[c] = Double(distance) * 0.06
        }
        for index in SudokuConstants.unitsOfCell[cell] {
            let unit = SudokuConstants.units[index]
            if unit.allSatisfy({ board.values[$0] == solution.values[$0] }) {
                for c in unit { add(c) }
            }
        }
        let digit = solution.values[cell]
        if completedDigits.contains(Int(digit)) {
            for c in 0..<81 where solution.values[c] == digit { add(c) }
        }
        return wave.isEmpty ? nil : Celebration(wave: wave)
    }
}
