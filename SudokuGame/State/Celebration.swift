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

    /// 落子格所在的行 / 列 / 宫中，刚好全部填对的单元；没有则返回 nil。
    static func completion(at cell: Int, board: Board, solution: Board) -> Celebration? {
        var wave: [Int: Double] = [:]
        for unit in SudokuConstants.units where unit.contains(cell) {
            guard unit.allSatisfy({ board.values[$0] == solution.values[$0] }) else { continue }
            for c in unit {
                let distance = max(abs(c / 9 - cell / 9), abs(c % 9 - cell % 9))
                wave[c] = Double(distance) * 0.06
            }
        }
        return wave.isEmpty ? nil : Celebration(wave: wave)
    }
}
