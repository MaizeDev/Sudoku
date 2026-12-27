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
    static func completion(at cell: Int, board: Board, solution: Board) -> Celebration? {
        var wave: [Int: Double] = [:]
        var groups = SudokuConstants.units.filter { $0.contains(cell) }
        // 同一个数字的 9 个位置全部填对时，一起播放
        let digit = solution.values[cell]
        if board.values[cell] == digit {
            groups.append((0..<81).filter { solution.values[$0] == digit })
        }
        for unit in groups {
            guard unit.allSatisfy({ board.values[$0] == solution.values[$0] }) else { continue }
            for c in unit {
                let distance = max(abs(c / 9 - cell / 9), abs(c % 9 - cell % 9))
                wave[c] = Double(distance) * 0.06
            }
        }
        return wave.isEmpty ? nil : Celebration(wave: wave)
    }
}
