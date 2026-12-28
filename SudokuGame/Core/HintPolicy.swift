//
//  HintPolicy.swift
//  SudokuGame / Core
//
//  提示次数的发布阶段配置。
//
//  测试阶段（.testing）：每局不限提示次数，方便验收所有提示级别与交互；
//  正式发布（.release）：每局 3 次，第 4 次会被 GameSession/AppModel 拒绝。
//
//  切换方式：只改下面 `HintPolicy.stage` 这一行即可，不要在运行时用环境变量/设置悄悄切换。
//

import Foundation

/// 发布阶段：决定提示次数策略。
public enum ReleaseStage: String, Codable, Sendable {
    /// 测试阶段：本局提示不限次数。
    case testing
    /// 正式发布：每局提示 3 次。
    case release
}

/// 提示策略的唯一事实来源（Single Source of Truth）。
public enum HintPolicy {
    /// 只有专项 Debug 构建的整局 UI 测试使用不限次数策略。
    #if DEBUG && HINT_PLAYTHROUGH
    public static let stage: ReleaseStage = {
        let env = ProcessInfo.processInfo.environment
        return env["SUDOKU_UITEST"] == "1" && env["SUDOKU_HINT_PLAYTHROUGH"] == "1" ? .testing : .release
    }()
    #else
    public static let stage: ReleaseStage = .release
    #endif

    /// 正式发布时每局允许的提示次数。
    public static let releaseLimit = 3

    /// 当前阶段的每局提示上限；`nil` 表示不限次数。
    public static var perGameLimit: Int? {
        limit(for: stage)
    }

    /// 当前阶段是否不限提示次数。
    public static var isUnlimited: Bool {
        perGameLimit == nil
    }

    /// 纯函数：给定发布阶段返回该阶段的每局上限（`.testing` → nil，`.release` → 3）。
    /// 单测可注入任意 stage 验证两种策略，而无需改动 `HintPolicy.stage`。
    public static func limit(for stage: ReleaseStage) -> Int? {
        switch stage {
        case .testing: return nil
        case .release: return releaseLimit
        }
    }

    /// 纯函数：已有计数 `used` 时，该阶段是否还允许请求提示。
    /// 仅作门禁判定；不会修改计数。测试阶段永远允许（即使旧存档 `hintsUsed` 已经很大）。
    public static func allowsRequest(used: Int, for stage: ReleaseStage) -> Bool {
        guard let limit = limit(for: stage) else { return true }
        return used < limit
    }

    /// 纯函数：该阶段是否允许继续请求（使用当前 `stage`）。
    public static func allowsRequest(used: Int) -> Bool {
        allowsRequest(used: used, for: stage)
    }

    /// 纯函数：该阶段剩余提示次数；`nil` 表示不限。
    public static func remaining(used: Int, for stage: ReleaseStage) -> Int? {
        guard let limit = limit(for: stage) else { return nil }
        return max(0, limit - used)
    }

    /// 设置页展示用文案。
    public static var displayText: String {
        switch stage {
        case .testing: return "测试阶段：不限次数"
        case .release: return "正式发布：每局 \(releaseLimit) 次"
        }
    }
}
