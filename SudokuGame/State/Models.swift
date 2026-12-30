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

    /// 兼容旧数据合并：以较大值为准；当前版本仅用于本地迁移，不涉及远端同步。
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
        }
        // 同一天也可能完成多局，以记录的追加顺序为准，而不是比较用时。
        if let last = recentCompleted.last {
            result.lastSeconds = last.seconds
        } else {
            // 旧存档没有完成序列，只有单一难度有完成记录时才可确定末局。
            let played = byDifficulty.values.filter { $0.completed > 0 }
            if played.count == 1 { result.lastSeconds = played.first?.lastSeconds }
        }
        return result
    }

    /// 最近完成记录，按完成顺序追加，最多保留 60 局。
    public var recentCompleted: [LatestResult] = []

    /// 先按难度筛选再截取，返回顺序为从新到旧。
    public func latestResults(for difficulty: Difficulty?, limit: Int) -> [LatestResult] {
        Array(recentCompleted.reversed().lazy
            .filter { difficulty == nil || $0.difficulty == difficulty }
            .prefix(max(0, limit)))
    }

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

    public var displayName: String {
        switch self {
        case .system: return "跟随系统"
        case .light: return "浅色"
        case .dark: return "深色"
        }
    }
}

public enum ThemePalette: String, Codable, CaseIterable, Sendable {
    case ocean = "OCEAN"

    public var displayName: String {
        switch self {
        case .ocean: return "默认配色"
        }
    }
}

public enum DigitHighlight: String, Codable, CaseIterable, Sendable {
    case fill, disc, outline, off

    var title: String {
        switch self {
        case .fill: return "底色"
        case .disc: return "圆底"
        case .outline: return "描边"
        case .off: return "关闭"
        }
    }
}

public enum ContinueCardStyle: String, Codable, Sendable {
    case classic, unified
}

public struct AppSettings: Codable, Equatable, Sendable {
    public var schemaVersion: Int = 1
    public var digitHighlight: DigitHighlight = .fill
    public var oneClickNoteBehavior: NoteBehavior = .fillMissing
    /// 错误次数上限（默认开启，3 次）。
    public var mistakeLimitEnabled: Bool = true
    /// 兼容旧设置存档；不参与当前提示规则。
    public var hintLimit: Int = 3
    public var soundEnabled: Bool = true
    public var hapticsEnabled: Bool = true
    public var animationsEnabled: Bool = true
    public var reduceMotionFollowsSystem: Bool = true
    public var themeMode: ThemeMode = .system
    public var continueCardStyle: ContinueCardStyle = .classic
    public var palette: ThemePalette = .ocean

    public init() {}

    enum CodingKeys: String, CodingKey {
        case schemaVersion, continueCardStyle, digitHighlight, oneClickNoteBehavior, hintLimit, soundEnabled, hapticsEnabled,
             animationsEnabled, reduceMotionFollowsSystem, themeMode, palette, mistakeLimitEnabled
    }

    private enum LegacyKeys: String, CodingKey {
        case lastStandardPalette
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        mistakeLimitEnabled = try c.decodeIfPresent(Bool.self, forKey: .mistakeLimitEnabled) ?? true
        digitHighlight = (try? c.decode(DigitHighlight.self, forKey: .digitHighlight)) ?? .fill
        oneClickNoteBehavior = try c.decodeIfPresent(NoteBehavior.self, forKey: .oneClickNoteBehavior) ?? .fillMissing
        hintLimit = try c.decodeIfPresent(Int.self, forKey: .hintLimit) ?? 3
        soundEnabled = try c.decodeIfPresent(Bool.self, forKey: .soundEnabled) ?? true
        hapticsEnabled = try c.decodeIfPresent(Bool.self, forKey: .hapticsEnabled) ?? true
        animationsEnabled = try c.decodeIfPresent(Bool.self, forKey: .animationsEnabled) ?? true
        reduceMotionFollowsSystem = try c.decodeIfPresent(Bool.self, forKey: .reduceMotionFollowsSystem) ?? true
        // 已停用的外观值不影响其他偏好；优先恢复旧存档记录的常规配色。
        continueCardStyle = (try? c.decode(ContinueCardStyle.self, forKey: .continueCardStyle)) ?? .classic
        themeMode = (try? c.decode(ThemeMode.self, forKey: .themeMode)) ?? .system
        let legacy = try decoder.container(keyedBy: LegacyKeys.self)
        palette = (try? c.decode(ThemePalette.self, forKey: .palette))
            ?? (try? legacy.decode(ThemePalette.self, forKey: .lastStandardPalette))
            ?? .ocean
    }
}
