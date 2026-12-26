//
//  HomeDifficultyStyle.swift
//  SudokuGame / State
//
//  首页难度选择样式（试用期三选一）。
//

import Foundation

public enum HomeDifficultyStyle: String, Codable, CaseIterable, Sendable {
    case card, grid, sheet

    public var displayName: String {
        switch self {
        case .card: return "难度卡"
        case .grid: return "宫格"
        case .sheet: return "按钮弹层"
        }
    }
}
