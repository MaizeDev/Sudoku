//
//  Models.swift
//  SudokuGame / State
//
//  存档、题目、统计、每日记录的数据模型（与 PRD 03 / 06 的 JSON 协议一致）。
//

import Foundation

// MARK: - AppMode

public enum GameMode: String, Codable, Sendable {
    case normal = "NORMAL"
    case daily = "DAILY"
}

// MARK: - Puzzle

public struct Puzzle: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var schemaVersion: Int = 1
    public var puzzleId: String
    public var difficulty: Difficulty
    public var score: Int
    public var maxTechnique: String
    public var initialBoard: String
    public var solutionBoard: String
    public var techniques: [String]?

    public var id: String { puzzleId }

    public init(schemaVersion: Int = 1, puzzleId: String, difficulty: Difficulty, score: Int,
                maxTechnique: String, initialBoard: String, solutionBoard: String, techniques: [String]? = nil) {
        self.schemaVersion = schemaVersion
        self.puzzleId = puzzleId
        self.difficulty = difficulty
        self.score = score
        self.maxTechnique = maxTechnique
        self.initialBoard = initialBoard
        self.solutionBoard = solutionBoard
        self.techniques = techniques
    }

    enum CodingKeys: String, CodingKey {
        case schemaVersion, puzzleId, difficulty, score, maxTechnique, initialBoard, solutionBoard, techniques
    }
}

/// 内置题库文件格式。
public struct PuzzleBankFile: Codable, Sendable {
    public var schemaVersion: Int
    public var generatedAt: String
    public var entries: [Puzzle]

    public init(schemaVersion: Int = 1, generatedAt: String, entries: [Puzzle]) {
        self.schemaVersion = schemaVersion
        self.generatedAt = generatedAt
        self.entries = entries
    }
}

// MARK: - 操作栈（撤销 / 重做）

public enum CellChangeKind: String, Codable, Sendable {
    case setValue
    case eraseValue
    case toggleNote
    case setNotes
}

public struct CellChange: Codable, Equatable, Sendable {
    public var kind: CellChangeKind
    public var cell: Int
    public var previousValue: UInt8
    public var newValue: UInt8
    public var previousNotes: CellMask
    public var newNotes: CellMask

    public init(kind: CellChangeKind, cell: Int, previousValue: UInt8, newValue: UInt8,
                previousNotes: CellMask, newNotes: CellMask) {
        self.kind = kind
        self.cell = cell
        self.previousValue = previousValue
        self.newValue = newValue
        self.previousNotes = previousNotes
        self.newNotes = newNotes
    }
}

/// 一步操作（可包含多个格子的变化，用于「自动清笔记」「一键笔记」）。
public struct Operation: Codable, Equatable, Sendable {
    public var changes: [CellChange]
    /// 该操作是否是一次有效填数（用于统计）。
    public var placedDigit: Int?

    public init(changes: [CellChange], placedDigit: Int? = nil) {
        self.changes = changes
        self.placedDigit = placedDigit
    }
}

// MARK: - 存档

public struct SaveData: Codable, Equatable, Sendable {
    public var schemaVersion: Int = 1
    public var puzzleId: String
    public var filled: String
    /// 81 个整数，bit0–bit8 对应候选数 1–9。
    public var notes: [Int]
    public var elapsedSeconds: Int
    public var mistakes: Int
    public var hintsUsed: Int
    public var operationStack: [Operation]
    public var redoStack: [Operation]
    public var status: String            // PLAYING / PAUSED / COMPLETED
    public var mode: String              // NORMAL / DAILY
    public var dailyDate: String?
    public var inputMode: String         // cellFirst / digitFirst / notes
    public var updatedAt: String
    /// 是否使用过「作弊类」提示（3 级提示），用于统计不刷新最佳。
    public var usedRevealHint: Bool
    /// 题面本身。变体题 / 生成题不在内置题库里，必须随存档保存才能恢复。
    public var puzzle: Puzzle? = nil

    public init(schemaVersion: Int = 1, puzzleId: String, filled: String, notes: [Int],
                elapsedSeconds: Int, mistakes: Int, hintsUsed: Int,
                operationStack: [Operation], redoStack: [Operation], status: String,
                mode: String, dailyDate: String?, inputMode: String, updatedAt: String,
                usedRevealHint: Bool, puzzle: Puzzle? = nil) {
        self.puzzle = puzzle
        self.schemaVersion = schemaVersion
        self.puzzleId = puzzleId
        self.filled = filled
        self.notes = notes
        self.elapsedSeconds = elapsedSeconds
        self.mistakes = mistakes
        self.hintsUsed = hintsUsed
        self.operationStack = operationStack
        self.redoStack = redoStack
        self.status = status
        self.mode = mode
        self.dailyDate = dailyDate
        self.inputMode = inputMode
        self.updatedAt = updatedAt
        self.usedRevealHint = usedRevealHint
    }

    public var board: Board { Board(string: filled) }
    public var noteMasks: [CellMask] { notes.map { CellMask($0 & 0x1FF) } }

    // 兼容旧版 / 缺字段：手动解码，字段可缺省。
    enum CodingKeys: String, CodingKey {
        case schemaVersion, puzzleId, filled, notes, elapsedSeconds, mistakes, hintsUsed,
             operationStack, redoStack, status, mode, dailyDate, inputMode, updatedAt, usedRevealHint, puzzle
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        puzzleId = try c.decode(String.self, forKey: .puzzleId)
        filled = try c.decode(String.self, forKey: .filled)
        notes = try c.decodeIfPresent([Int].self, forKey: .notes) ?? Array(repeating: 0, count: 81)
        elapsedSeconds = try c.decodeIfPresent(Int.self, forKey: .elapsedSeconds) ?? 0
        mistakes = try c.decodeIfPresent(Int.self, forKey: .mistakes) ?? 0
        hintsUsed = try c.decodeIfPresent(Int.self, forKey: .hintsUsed) ?? 0
        operationStack = try c.decodeIfPresent([Operation].self, forKey: .operationStack) ?? []
        redoStack = try c.decodeIfPresent([Operation].self, forKey: .redoStack) ?? []
        status = try c.decodeIfPresent(String.self, forKey: .status) ?? "PLAYING"
        mode = try c.decodeIfPresent(String.self, forKey: .mode) ?? "NORMAL"
        dailyDate = try c.decodeIfPresent(String.self, forKey: .dailyDate)
        inputMode = try c.decodeIfPresent(String.self, forKey: .inputMode) ?? "cellFirst"
        updatedAt = try c.decodeIfPresent(String.self, forKey: .updatedAt) ?? ""
        usedRevealHint = try c.decodeIfPresent(Bool.self, forKey: .usedRevealHint) ?? false
        puzzle = try c.decodeIfPresent(Puzzle.self, forKey: .puzzle)
    }
}

// MARK: - 统计

public struct DifficultyStats: Codable, Equatable, Sendable {
    public var started: Int = 0
    public var completed: Int = 0
    public var bestSeconds: Int? = nil
    public var totalSeconds: Int = 0
    /// 最近一次完成时间。
    public var lastSeconds: Int? = nil
    /// 最近 10 次开局的结果（true = 完成），用于「试试高一级」提示。
    public var recentAttempts: [Bool] = []

    public init(started: Int = 0, completed: Int = 0, bestSeconds: Int? = nil,
                totalSeconds: Int = 0, lastSeconds: Int? = nil) {
        self.started = started
        self.completed = completed
        self.bestSeconds = bestSeconds
        self.totalSeconds = totalSeconds
        self.lastSeconds = lastSeconds
    }

    enum CodingKeys: String, CodingKey {
        case started, completed, bestSeconds, totalSeconds, lastSeconds, recentAttempts
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        started = try c.decodeIfPresent(Int.self, forKey: .started) ?? 0
        completed = try c.decodeIfPresent(Int.self, forKey: .completed) ?? 0
        bestSeconds = try c.decodeIfPresent(Int.self, forKey: .bestSeconds)
        totalSeconds = try c.decodeIfPresent(Int.self, forKey: .totalSeconds) ?? 0
        lastSeconds = try c.decodeIfPresent(Int.self, forKey: .lastSeconds)
        recentAttempts = try c.decodeIfPresent([Bool].self, forKey: .recentAttempts) ?? []
    }

    public var completionRate: Double {
        started == 0 ? 0 : Double(completed) / Double(started)
    }
    public var averageSeconds: Int? {
        completed == 0 ? nil : totalSeconds / completed
    }

    /// 最近 10 局完成率（无记录时为 nil）。
    public var recent10CompletionRate: Double? {
        guard !recentAttempts.isEmpty else { return nil }
        let done = recentAttempts.filter { $0 }.count
        return Double(done) / Double(recentAttempts.count)
    }

    /// 合并冲突：以较大值为准（同步去重合并）。
    public static func merge(_ a: DifficultyStats, _ b: DifficultyStats) -> DifficultyStats {
        var r = a
        r.started = max(a.started, b.started)
        r.completed = max(a.completed, b.completed)
        r.totalSeconds = max(a.totalSeconds, b.totalSeconds)
        if let bb = b.bestSeconds { r.bestSeconds = min(a.bestSeconds ?? bb, bb) }
        r.lastSeconds = b.lastSeconds ?? a.lastSeconds
        r.recentAttempts = a.recentAttempts.count >= b.recentAttempts.count ? a.recentAttempts : b.recentAttempts
        return r
    }
}

public struct DailyStreak: Codable, Equatable, Sendable {
    public var current: Int = 0
    public var longest: Int = 0
    /// 最近一次点亮连胜的日期（YYYY-MM-DD），用于跨天计算。
    public var lastCompletedDate: String? = nil

    public init(current: Int = 0, longest: Int = 0, lastCompletedDate: String? = nil) {
        self.current = current
        self.longest = longest
        self.lastCompletedDate = lastCompletedDate
    }
}

public struct StatsData: Codable, Equatable, Sendable {
    public var schemaVersion: Int = 1
    public var byDifficulty: [String: DifficultyStats] = [:]
    public var dailyStreak: DailyStreak = DailyStreak()

    public init(schemaVersion: Int = 1, byDifficulty: [String: DifficultyStats] = [:],
                dailyStreak: DailyStreak = DailyStreak()) {
        self.schemaVersion = schemaVersion
        self.byDifficulty = byDifficulty
        self.dailyStreak = dailyStreak
    }

    public func stats(for difficulty: Difficulty) -> DifficultyStats {
        byDifficulty[difficulty.rawValue] ?? DifficultyStats()
    }

    public var all: DifficultyStats {
        var result = DifficultyStats()
        for d in Difficulty.allCases {
            let s = stats(for: d)
            result.started += s.started
            result.completed += s.completed
            result.totalSeconds += s.totalSeconds
            if let b = s.bestSeconds { result.bestSeconds = min(result.bestSeconds ?? b, b) }
            if let l = s.lastSeconds {
                if let cur = result.lastSeconds { result.lastSeconds = max(cur, l) } else { result.lastSeconds = l }
            }
        }
        return result
    }

    /// 最近完成的 30 局（按完成顺序）用于主力难度。
    public var recentCompleted: [LatestResult] = []

    public static func merge(_ a: StatsData, _ b: StatsData) -> StatsData {
        var r = a
        for (key, bs) in b.byDifficulty {
            r.byDifficulty[key] = DifficultyStats.merge(a.byDifficulty[key] ?? DifficultyStats(), bs)
        }
        r.dailyStreak.longest = max(a.dailyStreak.longest, b.dailyStreak.longest)
        if let da = a.dailyStreak.lastCompletedDate, let db = b.dailyStreak.lastCompletedDate, db < da {
            r.dailyStreak.lastCompletedDate = da
        } else {
            r.dailyStreak.lastCompletedDate = b.dailyStreak.lastCompletedDate ?? a.dailyStreak.lastCompletedDate
        }
        if let da = a.dailyStreak.lastCompletedDate, let db = b.dailyStreak.lastCompletedDate,
           da == db {
            r.dailyStreak.current = max(a.dailyStreak.current, b.dailyStreak.current)
        } else {
            r.dailyStreak.current = a.dailyStreak.lastCompletedDate == r.dailyStreak.lastCompletedDate
                ? a.dailyStreak.current : b.dailyStreak.current
        }
        return r
    }

    enum CodingKeys: String, CodingKey {
        case schemaVersion, byDifficulty, dailyStreak, recentCompleted
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        byDifficulty = try c.decodeIfPresent([String: DifficultyStats].self, forKey: .byDifficulty) ?? [:]
        dailyStreak = try c.decodeIfPresent(DailyStreak.self, forKey: .dailyStreak) ?? DailyStreak()
        recentCompleted = try c.decodeIfPresent([LatestResult].self, forKey: .recentCompleted) ?? []
    }
}

/// 最近完成记录（主力难度计算用）。
public struct LatestResult: Codable, Equatable, Sendable {
    public var difficulty: Difficulty
    public var seconds: Int
    public var date: String

    public init(difficulty: Difficulty, seconds: Int, date: String) {
        self.difficulty = difficulty
        self.seconds = seconds
        self.date = date
    }
}

// MARK: - 每日记录

public enum DailyStatus: String, Codable, Sendable {
    case notStarted = "NOT_STARTED"
    case inProgress = "IN_PROGRESS"
    case completed = "COMPLETED"
}

public struct DailyRecord: Codable, Equatable, Sendable {
    public var status: DailyStatus
    public var difficulty: Difficulty
    public var seconds: Int
    public var mistakes: Int

    public init(status: DailyStatus, difficulty: Difficulty, seconds: Int, mistakes: Int) {
        self.status = status
        self.difficulty = difficulty
        self.seconds = seconds
        self.mistakes = mistakes
    }
}

// MARK: - 设置

public enum ErrorCheckMode: String, Codable, CaseIterable, Sendable {
    case realtime = "REALTIME"
    case onComplete = "ON_COMPLETE"
    case off = "OFF"

    public var displayName: String {
        switch self {
        case .realtime: return "实时标红冲突"
        case .onComplete: return "仅完成时检查"
        case .off: return "关闭错误检查"
        }
    }
}

public enum NoteBehavior: String, Codable, CaseIterable, Sendable {
    case overwrite = "OVERWRITE"
    case fillMissing = "FILL_MISSING"

    public var displayName: String {
        switch self {
        case .overwrite: return "覆盖已有笔记"
        case .fillMissing: return "仅补全空缺"
        }
    }
}

public enum ThemeMode: String, Codable, CaseIterable, Sendable {
    case system = "SYSTEM"
    case light = "LIGHT"
    case dark = "DARK"
    /// v1 遗留：旧存档里 `themeMode == "CHRISTMAS"` 也用于推断 `AppTheme.christmas`。
    case christmas = "CHRISTMAS"

    public var displayName: String {
        switch self {
        case .system: return "跟随系统"
        case .light: return "浅色"
        case .dark: return "深色"
        case .christmas: return "圣诞 3D"
        }
    }
}

public enum ThemePalette: String, Codable, CaseIterable, Sendable {
    case ocean = "OCEAN"
    case paper = "PAPER"
    case midnight = "MIDNIGHT"
    case christmas = "CHRISTMAS"
    case nord = "NORD"
    case rose = "ROSE"
    case mocha = "MOCHA"
    case gruvbox = "GRUVBOX"

    public var displayName: String {
        switch self {
        case .ocean: return "深海蓝"
        case .paper: return "纸墨"
        case .midnight: return "午夜紫"
        case .christmas: return "圣诞 3D"
        case .nord: return "极地"
        case .rose: return "玫瑰松"
        case .mocha: return "摩卡"
        case .gruvbox: return "复古暖"
        }
    }
}

/// 用户可见的整套主题（v2）：默认 = 现有液态玻璃 UI；圣诞节 = 全新可爱 3D 画风 UI。
/// 旧的 `palette` / `themeMode` 字段保留仅用于旧存档解码，设置页不再暴露。
public enum AppTheme: String, Codable, CaseIterable, Sendable {
    case standard = "DEFAULT"
    case christmas = "CHRISTMAS"

    public var displayName: String {
        switch self {
        case .standard: return "默认"
        case .christmas: return "圣诞节"
        }
    }
}

public struct AppSettings: Codable, Equatable, Sendable {
    public var oneClickNoteBehavior: NoteBehavior = .fillMissing
    public var autoClearNotes: Bool = true
    public var errorCheck: ErrorCheckMode = .realtime
    /// 错误次数上限（默认开启，3 次）。
    public var mistakeLimitEnabled: Bool = true
    public var hintLimit: Int = 3
    public var soundEnabled: Bool = true
    public var soundVolume: Double = 0.7
    public var hapticsEnabled: Bool = true
    public var animationsEnabled: Bool = true
    public var reduceMotionFollowsSystem: Bool = true
    /// 用户选择的整套主题（v2）。默认 `.standard`（现有液态玻璃 UI）。
    public var theme: AppTheme = .standard
    /// 旧版明暗模式：`theme == .standard` 时仍生效；`.christmas` 时忽略。
    public var themeMode: ThemeMode = .system
    /// 旧版色板：`theme == .standard` 时仍生效（ocean/paper/midnight）；`.christmas` 时由 `selectTheme` 设为 `.christmas`。
    public var palette: ThemePalette = .ocean
    /// 默认主题最后一次使用的色板（由 `selectTheme` 维护）：从圣诞节切回默认时恢复它；旧存档缺省时按 `palette` 推断。
    public var lastStandardPalette: ThemePalette = .ocean
    /// iOS 底部数字键盘偏好（macOS 忽略）。
    public var showBottomKeypad: Bool = true

    public init() {}

    enum CodingKeys: String, CodingKey {
        case oneClickNoteBehavior, autoClearNotes, errorCheck, hintLimit, soundEnabled, soundVolume,
             hapticsEnabled, animationsEnabled, reduceMotionFollowsSystem, theme, themeMode, palette,
             lastStandardPalette, showBottomKeypad, mistakeLimitEnabled
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        mistakeLimitEnabled = try c.decodeIfPresent(Bool.self, forKey: .mistakeLimitEnabled) ?? true
        oneClickNoteBehavior = try c.decodeIfPresent(NoteBehavior.self, forKey: .oneClickNoteBehavior) ?? .fillMissing
        autoClearNotes = try c.decodeIfPresent(Bool.self, forKey: .autoClearNotes) ?? true
        errorCheck = try c.decodeIfPresent(ErrorCheckMode.self, forKey: .errorCheck) ?? .realtime
        hintLimit = try c.decodeIfPresent(Int.self, forKey: .hintLimit) ?? 3
        soundEnabled = try c.decodeIfPresent(Bool.self, forKey: .soundEnabled) ?? true
        soundVolume = try c.decodeIfPresent(Double.self, forKey: .soundVolume) ?? 0.7
        hapticsEnabled = try c.decodeIfPresent(Bool.self, forKey: .hapticsEnabled) ?? true
        animationsEnabled = try c.decodeIfPresent(Bool.self, forKey: .animationsEnabled) ?? true
        reduceMotionFollowsSystem = try c.decodeIfPresent(Bool.self, forKey: .reduceMotionFollowsSystem) ?? true
        // 容错：未知 rawValue（如旧版本读到新版本的 "CHRISTMAS"）不应让整份设置解码失败回落默认值。
        themeMode = (try? c.decodeIfPresent(ThemeMode.self, forKey: .themeMode)) ?? .system
        palette = (try? c.decodeIfPresent(ThemePalette.self, forKey: .palette)) ?? .ocean
        showBottomKeypad = try c.decodeIfPresent(Bool.self, forKey: .showBottomKeypad) ?? true
        if let saved = try? c.decodeIfPresent(ThemePalette.self, forKey: .lastStandardPalette) {
            lastStandardPalette = saved
        } else {
            lastStandardPalette = (palette == .christmas || themeMode == .christmas) ? .ocean : palette
        }
        // v2 主题：新字段缺失（v1 / 基线存档）时按旧字段推断；未知 rawValue 回落默认。
        if let decoded = try? c.decodeIfPresent(AppTheme.self, forKey: .theme) {
            theme = decoded
        } else if palette == .christmas || themeMode == .christmas {
            theme = .christmas
        } else {
            theme = .standard
        }
    }
}

// MARK: - 主题联动（v2）

public extension AppSettings {
    /// 设置页两张主题大卡片的唯一入口：
    /// - 切到 `.christmas`：`theme = .christmas`，同时 `palette = .christmas`（供 `Palette.resolved` 注入可爱 3D 色板），
    ///   并记住进入前使用的默认色板。
    /// - 切回 `.standard`：`theme = .standard`；若当前色板是 `.christmas` 则恢复上次的默认色板（从未改过即 `.ocean`），
    ///   回到原有液态玻璃外观。
    mutating func selectTheme(_ newTheme: AppTheme) {
        switch newTheme {
        case .christmas:
            if palette != .christmas { lastStandardPalette = palette }
            theme = .christmas
            palette = .christmas
        case .standard:
            theme = .standard
            if palette == .christmas {
                // 恢复到进入圣诞节之前的默认色板（通常是 ocean）；旧存档里已是 .christmas 但没有记录时回落 ocean。
                palette = lastStandardPalette == .christmas ? .ocean : lastStandardPalette
            }
        }
    }

    /// 默认主题实际生效的色板：`.standard` 用 `palette`；`.christmas` 一律 `.christmas`。
    var activePalette: ThemePalette {
        theme == .christmas ? .christmas : palette
    }
}
