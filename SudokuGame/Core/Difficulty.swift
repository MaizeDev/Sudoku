//
//  Difficulty.swift
//  SudokuGame / Core
//

import Foundation

public enum Difficulty: String, Codable, CaseIterable, Comparable, Sendable {
    case easy = "EASY"
    case medium = "MEDIUM"
    case hard = "HARD"
    case expert = "EXPERT"
    case extreme = "EXTREME"

    public var order: Int {
        switch self {
        case .easy: return 0
        case .medium: return 1
        case .hard: return 2
        case .expert: return 3
        case .extreme: return 4
        }
    }

    public var displayName: String {
        switch self {
        case .easy: return "入门"
        case .medium: return "进阶"
        case .hard: return "困难"
        case .expert: return "专家"
        case .extreme: return "极限"
        }
    }

    public var subtitle: String {
        switch self {
        case .easy: return "唯一余数 · 隐性唯一"
        case .medium: return "区块摒除 · 数对"
        case .hard: return "隐性数对 · 摩天楼 · XY-Wing"
        case .expert: return "三阶鱼 · W-Wing · 单数链"
        case .extreme: return "四阶鱼 · AIC · ALS-XZ"
        }
    }

    public var symbolName: String {
        switch self {
        case .easy: return "leaf.fill"
        case .medium: return "circle.hexagongrid.fill"
        case .hard: return "flame.fill"
        case .expert: return "bolt.fill"
        case .extreme: return "crown.fill"
        }
    }

    public var next: Difficulty? {
        Difficulty(rawValue: rawValue).flatMap { d in
            Difficulty.allCases.first { $0.order == d.order + 1 }
        }
    }

    public var previous: Difficulty? {
        Difficulty.allCases.first { $0.order == order - 1 }
    }

    public static func < (lhs: Difficulty, rhs: Difficulty) -> Bool {
        lhs.order < rhs.order
    }

    /// 由「所用最高技巧」判定难度档（PRD 01 技巧分级）。
    public static func band(forTechnique technique: Technique) -> Difficulty {
        switch technique {
        case .nakedSingle, .hiddenSingle: return .easy
        case .pointing, .claiming, .nakedPair, .hiddenPair, .nakedTriple: return .medium
        case .hiddenTriple, .xWing, .skyscraper, .xyWing, .bugPlusOne: return .hard
        case .swordfish, .xyzWing, .wWing, .simpleColoring: return .expert
        case .jellyfish, .xChain, .aic, .alsXZ: return .extreme
        }
    }

    /// 各档最低分数（用于题库统计展示）。
    public var minimumScore: Int {
        switch self {
        case .easy: return 10
        case .medium: return 30
        case .hard: return 80
        case .expert: return 180
        case .extreme: return 350
        }
    }
}
