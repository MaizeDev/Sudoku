//
//  AppModel.swift
//  SudokuGame / State
//
//  应用级状态与动作：设置、存档、统计、每日记录、对局生命周期。
//  界面只与本模型交互，持久化统一走 LocalRepository。
//

import Foundation
import SwiftUI
import Observation
import Combine

public enum AppRoute: Equatable {
    case home
    case game
    case daily
    case calendar
    case stats
    case settings
}

@MainActor
public final class AppModel: ObservableObject {
    public static let shared = AppModel()

    // MARK: 依赖
    public let repository: LocalRepository
    public let bank: PuzzleBank

    // MARK: 持久化状态
    @Published public var settings: AppSettings { didSet { persistSettings() } }
    @Published public private(set) var stats: StatsData
    @Published public private(set) var dailyRecords: [String: DailyRecord]
    @Published public private(set) var recentPuzzleIds: [String]
    @Published public private(set) var activeSave: SaveData?
    @Published public private(set) var hasEverStarted: Bool

    // MARK: 运行时
    @Published public var route: AppRoute = .home
    @Published public var session: GameSession? { didSet { scheduleTimer() } }
    @Published public var selectedCell: Int? = nil
    @Published public var selectedDigit: Int? = nil
    @Published public var inputMode: GameSession.InputMode = .cellFirst
    @Published public var isTimerRunning: Bool = false
    @Published public var showCompletionSheet: Bool = false
    @Published public var completionSummary: CompletionSummary? = nil
    @Published public var showNoteChoiceDialog: Bool = false
    @Published public var showResetConfirm: Bool = false
    @Published public var showAbandonConfirm: Bool = false
    @Published public var pendingNewGameDifficulty: Difficulty? = nil
    @Published public var toastMessage: String? = nil
    @Published public var dailySelectedDate: String = DateKey.key(for: Date())
    @Published public var dailyCalendarMonth: Date = Date()
    @Published public var dailySelectedDifficulty: Difficulty = .easy
    @Published public var syncStatusText: String = "本地已保存"
    @Published public var seenVariantKeys: [String] = []
    @Published public var generatedPuzzles: [Difficulty: [Puzzle]] = [:]
    @Published public var isGeneratingPuzzle: Bool = false
    /// 当前对局是否由新生成/变体而来（结算页不显示「再来一局」时用）。
    public var generationTask: Task<Void, Never>? = nil
    private var generationTaskID = UUID()
    private var pendingGenerationDifficulties: [Difficulty] = []
    private var seenVariantSet: Set<String> = []

    /// 开每日题会覆盖未完成对局时，先暂存请求等用户确认。
    @Published public var pendingDaily: (dateKey: String, difficulty: Difficulty)? = nil

    public var dismissOnNextBackground: Bool = false
    /// 数字锁：选中的待填数字（仅 playing 时有效，1...9）。用户可长按/再点解锁。
    @Published public var lockedDigit: Int? = nil
    /// 进入笔记模式前的输入方式（退出笔记时恢复；digitFirst 需用户重新选数才锁定）。
    private var modeBeforeNotes: GameSession.InputMode? = nil

    // MARK: 计时内部状态（单调时钟 anchor + 已累计秒数，Timer 只负责刷新）
    private var timer: Timer?
    /// 当前计时锚点（单调时钟，不受系统时间调整影响）；nil = 计时器未在走。
    private var timerAnchor: TimeInterval? = nil
    /// 锚点时 session.elapsedSeconds 中已确认的整秒。
    private var timerBaseElapsed: Int = 0
    /// 最近一次写入 session.elapsedSeconds 的值（避免无变化的重复发布）。
    private var timerLastPublished: Int = -1
    /// 是否已真正 startTimer 调度循环（startTimer:false 的测试模型不创建 Timer）。
    private var timerLoopAllowed: Bool = false
    /// 持久化节流：至少间隔 5 秒才写一次盘。
    private let timerPersistInterval: TimeInterval = 5
    /// 最近一次计时自动落盘时的整秒（用于每 5 秒写一次，避免每 tick 重复写）。
    private var lastTimerPersistedElapsed: Int = -1
    private var toastTask: Task<Void, Never>?
    private var lastPersistAt: Date = .distantPast

    // 依赖注入初始化（单测 / 预览）
    public init(repository: LocalRepository? = nil, bank: PuzzleBank? = nil, startTimer: Bool = true) {
        self.repository = repository ?? LocalRepository(store: UserDefaultsStore())
        self.bank = bank ?? PuzzleBank.load()
        // 先写入基础值，期间 @Published didSet 触发的 scheduleTimer 会因 session == nil 安全空转。
        self.timerLoopAllowed = startTimer
        self.settings = self.repository.loadSettings()
        self.stats = self.repository.loadStats()
        self.dailyRecords = self.repository.loadDailyRecords()
        self.recentPuzzleIds = self.repository.loadRecentPuzzleIds()
        let save = self.repository.loadSave()
        self.activeSave = save
        self.hasEverStarted = save != nil
        // 恢复上次对局（若存在且题库还有该题；已完成的存档不再恢复）
        if let save, save.status != "COMPLETED", let puzzle = save.puzzle ?? self.bank.puzzle(id: save.puzzleId) {
            var restored = GameSession(puzzle: puzzle, save: save, hintLimit: self.settings.hintLimit)
            restored.prepareSolutionSteps()
            // 数字锁不持久化；笔记模式要和界面状态一致。
            if restored.inputMode != .notes { restored.inputMode = .cellFirst }
            // 停在首页时不应计时，点「继续游戏」再恢复。
            restored.pause()
            self.session = restored
            self.inputMode = restored.inputMode
        }
        self.dailySelectedDifficulty = StatsEngine.mainDifficulty(stats: self.stats)
        self.seenVariantKeys = self.repository.loadSeenVariantKeys()
        self.seenVariantSet = Set(self.seenVariantKeys)
        self.lastPersistAt = .distantPast
        if startTimer { scheduleTimer() }
    }

    // MARK: - 日期

    public var todayKey: String { DateKey.key(for: Date()) }

    // MARK: - 设置持久化

    func persistSettings() {
        repository.saveSettings(settings)
        // 提示次数由 HintPolicy 统一决定；旧字段 settings.hintLimit 仅保留存档兼容，不再同步给会话作为门禁。
    }

    // MARK: - 计时

    /// 计时是否应当运行：有会话、进行中、未完成，且构造时允许调度定时器（startTimer）。
    private var timerShouldBeRunning: Bool {
        timerLoopAllowed && session != nil && session?.status == .playing && !(session?.isCompleted ?? true)
    }

    /// 单调时钟（秒，带亚秒精度）。不受系统时间被修改 / 时区切换影响。
    private func monotonicNow() -> TimeInterval {
        TimeInterval(DispatchTime.now().uptimeNanoseconds) / 1_000_000_000
    }

    /// 幂等调度：
    /// - 应运行且没有计时器/锚点 → 以当前 session.elapsedSeconds 为基线启动；
    /// - 已在运行 → 不重启、不重置锚点（避免每个 tick 丢秒）；
    /// - 不应运行 → 停表并把已走过时间结算进 session。
    private func scheduleTimer() {
        if timerShouldBeRunning {
            if timer == nil || timerAnchor == nil {
                startTimerEngine()
            } else if !isTimerRunning {
                isTimerRunning = true
            }
        } else if timer != nil || timerAnchor != nil || isTimerRunning {
            stopTimerEngine()
        }
    }

    private func startTimerEngine() {
        timer?.invalidate()
        let base = session?.elapsedSeconds ?? 0
        timerBaseElapsed = base
        timerLastPublished = base
        lastTimerPersistedElapsed = -1
        timerAnchor = monotonicNow()
        isTimerRunning = true
        let t = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.timerTick() }
        }
        t.tolerance = 0.05
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    /// 停止计时：先把「基线 + 锚点至今的整秒」结算进仍绑定着的 session（暂停/切后台/返回首页都不丢秒），
    /// 再作废 Timer 与锚点。若 session 已被外部替换（新局/重开/放弃），不会把旧局时间写到新会话上。
    private func stopTimerEngine() {
        let anchor = timerAnchor
        let base = timerBaseElapsed
        timerAnchor = nil
        timer?.invalidate()
        timer = nil
        isTimerRunning = false
        guard let anchor, var s = session, s.elapsedSeconds == timerLastPublished else { return }
        // 已完成的对局：用时以完赛瞬间的 elapsedSeconds 为准，不再补秒（保证结算 summary.seconds 与盘面一致）。
        guard !s.isCompleted, s.status != .completed else { return }
        let elapsed = base + max(0, Int(monotonicNow() - anchor))
        if s.elapsedSeconds != elapsed {
            s.elapsedSeconds = max(s.elapsedSeconds, elapsed)
            timerLastPublished = s.elapsedSeconds
            session = s // didSet → scheduleTimer()：此时 shouldRun == false 且已无 timer/anchor → 安全空转
        }
    }

    /// 当前会话被程序性替换/重开（仍在 playing）时，以该会话自己的 elapsedSeconds 重新建立计时锚点。
    private func rebindTimerAnchor() {
        guard timerAnchor != nil, let s = session else { return }
        timerBaseElapsed = s.elapsedSeconds
        timerLastPublished = s.elapsedSeconds
        timerAnchor = monotonicNow()
        lastTimerPersistedElapsed = -1
    }

    /// 把「基线 + 锚点至今的整秒」写入 session.elapsedSeconds（只更新显示值，不推进锚点）。
    /// 返回本次是否真的改了秒数。
    @discardableResult
    private func flushElapsed() -> Bool {
        guard let anchor = timerAnchor, var s = session else { return false }
        if s.elapsedSeconds != timerLastPublished {
            // 会话被外部替换或改动（新局 / 重开 / 读档）：以当前会话自己的 elapsed 为基线重新锚定。
            timerBaseElapsed = s.elapsedSeconds
            timerLastPublished = s.elapsedSeconds
            timerAnchor = monotonicNow()
            return false
        }
        let elapsed = timerBaseElapsed + max(0, Int(monotonicNow() - anchor))
        // 单调不回退：即使系统时钟异常，显示值也不减少。
        let clamped = max(s.elapsedSeconds, elapsed)
        guard clamped != s.elapsedSeconds else { return false }
        s.elapsedSeconds = clamped
        timerLastPublished = clamped
        // 写回 @Published session；didSet → scheduleTimer() 幂等（运行中不重启、锚点保持不变）。
        session = s
        return true
    }

    /// Timer 回调：只负责把单调时钟算出的整秒刷新到 session，并每 5 秒持久化一次（不每次都写盘）。
    private func timerTick() {
        guard timerShouldBeRunning, timerAnchor != nil else {
            scheduleTimer()
            return
        }
        guard flushElapsed() else { return }
        let elapsed = session?.elapsedSeconds ?? 0
        let interval = Int(timerPersistInterval)
        let lastSaved = lastTimerPersistedElapsed >= 0 ? lastTimerPersistedElapsed : timerBaseElapsed
        // 每累计满 5 秒落盘一次；即使某次 tick 被主线程延迟跳过整点，也会在下一 tick 补上。
        guard interval > 0, elapsed - lastSaved >= interval,
              Date().timeIntervalSince(lastPersistAt) >= timerPersistInterval - 0.5 else { return }
        lastTimerPersistedElapsed = elapsed
        persistActiveSave()
    }

    // MARK: - 首页动作

    public func continueGame() {
        celebration = nil
        guard session != nil else { return }
        route = .game
        if session?.status == .paused { resume() }
    }

    /// 开始新局（普通模式）。
    /// 取题策略：同难度题库题 → 库存未做完时优先出错题；全部做过后用同构变体 + 真·后台生成补新题。
    /// 若存在未完成对局，会被放弃（统计规则：放弃局不计平均、不计完成）。
    public func startNewGame(difficulty: Difficulty) {
        if let old = session, !old.isCompleted, old.status != .completed {
            StatsEngine.recordAbandoned(difficulty: old.puzzle.difficulty, stats: &stats)
            repository.saveStats(stats)
        }
        // 先看后台新生成好的题目有没有存货
        if let made = generatedPuzzles[difficulty]?.popLast() {
            loadGame(puzzle: made, mode: .normal, dailyDate: nil)
            route = .game
            // 消费一题后立即在后台补充，所有难度都能持续获得新题。
            queueFreshPuzzle(difficulty: difficulty)
            return
        }
        // 再看是否有未做过的库存题；没有则先给立即可玩的变体，再后台生成全新题备好。
        let fresh = bank.randomPuzzle(difficulty: difficulty, excluding: Set(recentPuzzleIds))
        let allSeen = fresh == nil || recentPuzzleIds.contains(fresh!.puzzleId)
        let starting = fresh ?? bank.pool(for: difficulty).first
        if let puzzle = starting, !allSeen {
            loadGame(puzzle: puzzle, mode: .normal, dailyDate: nil)
            route = .game
            // 开局后顺手在后台补一道全新题（不阻塞对局）
            queueFreshPuzzle(difficulty: difficulty)
            return
        }
        // 库存该难度已全部做过（或为空）：用同构变体/新生成题继续无限可玩
        if let base = bank.randomPuzzle(difficulty: difficulty, excluding: []) {
            let variant = makeVariant(from: base, difficulty: difficulty) ?? base
            loadGame(puzzle: variant, mode: .normal, dailyDate: nil)
            route = .game
            queueFreshPuzzle(difficulty: difficulty)
            return
        }
        // 题库为空：直接后台生成一题
        beginGeneratedGame(difficulty: difficulty)
    }

    /// 确认「放弃当前对局并开始新局」。
    public func confirmReplaceAndStart() {
        guard let d = pendingNewGameDifficulty else { return }
        pendingNewGameDifficulty = nil
        showAbandonConfirm = false
        startNewGame(difficulty: d)
    }

    public func cancelReplace() {
        pendingNewGameDifficulty = nil
        showAbandonConfirm = false
    }

    /// 变体题：同解空间变换（数字置换、行列带/列带内置换、转置），唯一解不变；重新逻辑求解评定分数与技巧档。
    /// 变体后难度档不一致或已出现过的签名 → 返回 nil 换别的基题/变换。
    public func makeVariant(from base: Puzzle, difficulty: Difficulty) -> Puzzle? {
        var rng = SudokuGenerator.RNG(seed: UInt64(Date().timeIntervalSince1970 * 1_000_000) ^ UInt64.random(in: 0...UInt64.max))
        for _ in 0..<14 {
            guard let v = PuzzleVariantEngine.variant(of: base, rng: &rng) else { continue }
            if seenVariantSet.contains(variantSignature(v)) { continue }
            recordSeenVariant(v)
            return v
        }
        return nil
    }

    public func variantSignature(_ p: Puzzle) -> String {
        // 规范化去重：只取初始盘面（变体间题面不同即视为新题）
        p.initialBoard
    }

    private func recordSeenVariant(_ p: Puzzle) {
        let key = variantSignature(p)
        seenVariantSet.insert(key)
        seenVariantKeys.append(key)
        if seenVariantKeys.count > 300 { seenVariantKeys.removeFirst(seenVariantKeys.count - 300) }
        repository.saveSeenVariantKeys(seenVariantKeys)
    }

    /// 后台离线真·生成一道新题（唯一解+纯逻辑可解+最高技巧落在该档），更慢但每次都是全新题面；
    /// 完成后供下次开始同难度时优先使用，或在当前无对局时直接开始。
    public func queueFreshPuzzle(difficulty: Difficulty) {
        guard generatedPuzzles[difficulty, default: []].isEmpty else { return }
        if generationTask != nil {
            if !pendingGenerationDifficulties.contains(difficulty), generatedPuzzles[difficulty, default: []].isEmpty {
                pendingGenerationDifficulties.append(difficulty)
            }
            return
        }
        startBackgroundGeneration(difficulty: difficulty)
    }

    private func startBackgroundGeneration(difficulty: Difficulty) {
        let taskID = UUID()
        generationTaskID = taskID
        isGeneratingPuzzle = true
        let seed = UInt64.random(in: 0...UInt64.max)
        generationTask = Task.detached(priority: .utility) { [weak self] in
            let generated = PuzzleFactory.generate(difficulty: difficulty, seed: seed, timeout: 30)
            await MainActor.run { [weak self] in
                guard let self, self.generationTaskID == taskID else { return }
                self.isGeneratingPuzzle = false
                self.generationTask = nil
                if let g = generated {
                    self.recordSeenVariant(g)
                    // 只保留一道待玩新题，避免切换难度或长时间运行造成缓存无限增长。
                    self.generatedPuzzles[difficulty] = [g]
                    self.flashToast("已备好一道全新「\(difficulty.displayName)」题，下次开局优先出题")
                }
                while !self.pendingGenerationDifficulties.isEmpty {
                    let next = self.pendingGenerationDifficulties.removeFirst()
                    if self.generatedPuzzles[next, default: []].isEmpty {
                        self.startBackgroundGeneration(difficulty: next)
                        break
                    }
                }
            }
        }
    }

    /// 题库为空时直接生成并开局。
    public func beginGeneratedGame(difficulty: Difficulty) {
        isGeneratingPuzzle = true
        flashToast("正在生成全新「\(difficulty.displayName)」题目…")
        let seed = UInt64.random(in: 0...UInt64.max)
        generationTask?.cancel()
        generationTaskID = UUID()
        pendingGenerationDifficulties = []
        let taskID = UUID()
        generationTaskID = taskID
        generationTask = Task.detached(priority: .userInitiated) { [weak self] in
            let generated = PuzzleFactory.generate(difficulty: difficulty, seed: seed, timeout: 90)
            await MainActor.run { [weak self] in
                guard let self, self.generationTaskID == taskID else { return }
                self.isGeneratingPuzzle = false
                self.generationTask = nil
                if let g = generated {
                    self.loadGame(puzzle: g, mode: .normal, dailyDate: nil)
                    self.route = .game
                    self.queueFreshPuzzle(difficulty: difficulty)
                } else {
                    self.flashToast("题目生成超时，请重试")
                }
            }
        }
    }

    private func loadGame(puzzle: Puzzle, mode: GameMode, dailyDate: String?) {
        celebration = nil
        activeHint = nil
        var s = GameSession(puzzle: puzzle, mode: mode, dailyDate: dailyDate, hintLimit: settings.hintLimit)
        s.inputMode = .cellFirst
        s.prepareSolutionSteps()
        bonusMistakes = 0
        session = s
        rebindTimerAnchor()
        lockedDigit = nil
        modeBeforeNotes = nil
        activeHint = nil
        hintTask?.cancel()
        selectedCell = nil
        selectedDigit = nil
        inputMode = s.inputMode
        showCompletionSheet = false
        completionSummary = nil
        // 记录开始
        StatsEngine.recordStarted(difficulty: puzzle.difficulty, stats: &stats)
        repository.saveStats(stats)
        recentPuzzleIds.append(puzzle.puzzleId)
        recentPuzzleIds = Array(recentPuzzleIds.suffix(40))
        repository.saveRecentPuzzleIds(recentPuzzleIds)
        hasEverStarted = true
        persistActiveSave()
        scheduleTimer()
    }

    public func resume() {
        guard session != nil else { return }
        session?.resume()
        scheduleTimer()
    }

    public func pause() {
        guard session != nil, session?.status == .playing, !(session?.isCompleted ?? true) else { return }
        session?.pause()
        persistActiveSave()
        scheduleTimer()
    }

    /// 切后台 / 退出时调用。
    public func handleBackground() {
        if session?.status == .playing { pause() }
        persistActiveSave()
    }

    /// 应用恢复到前台：不自动继续，用户点「继续游戏」。
    public func handleActive() {}


    public func handleForeground() {}

    public func persistActiveSave() {
        guard let s = session else { return }
        let save = s.toSave()
        activeSave = save
        repository.saveGame(save)
        hasEverStarted = true
        lastPersistAt = Date()
    }

    public func abandonCurrentGame() {
        guard let s = session, !s.isCompleted else { return }
        StatsEngine.recordAbandoned(difficulty: s.puzzle.difficulty, stats: &stats)
        repository.saveStats(stats)
        session?.abandon()
        // 放弃后清空当前存档（下次“继续”不再出现）
        session = nil
        activeSave = nil
        repository.saveGame(nil)
        lockedDigit = nil
        modeBeforeNotes = nil
        activeHint = nil
        hintTask?.cancel()
        selectedCell = nil
        selectedDigit = nil
        inputMode = .cellFirst
        scheduleTimer()
        route = .home
    }

    public func restartCurrentGame() {
        bonusMistakes = 0
        session?.restart()
        rebindTimerAnchor()
        lockedDigit = nil
        modeBeforeNotes = nil
        selectedDigit = nil
        inputMode = .cellFirst
        selectedCell = nil
        showCompletionSheet = false
        activeHint = nil
        hintTask?.cancel()
        scheduleTimer()
        persistActiveSave()
    }

    public func returnHome() {
        celebration = nil
        // 先暂停（会把已走过的整秒结算进 session），再落盘，保证返回首页时用时是最新的。
        if session?.status == .playing { pause() }
        persistActiveSave()
        scheduleTimer()
        route = .home
    }

    // MARK: - 游戏输入（界面调用）

    public func selectCell(_ cell: Int) {
        guard let s = session, s.status == .playing, !s.isCompleted, (0..<81).contains(cell) else { return }
        Haptics.shared.select(settings: settings)
        if let d = lockedDigit {
            selectedCell = cell
            // 锁数字模式下只填空格（实时检查时也可改正标红的错数），已填的数字只选中不覆盖。
            guard canFill(cell, in: s) else { return }
            applyInput(digit: d, at: cell)
            return
        }
        // 非「先选数字」模式下点到有数字的格子：清掉键盘上残留的选中数字，高亮跟随该格。
        if inputMode != .digitFirst && s.board.values[cell] != 0 { selectedDigit = nil }
        guard s.initialBoard.values[cell] == 0 else {
            selectedCell = cell
            return
        }
        if inputMode == .digitFirst, let d = selectedDigit {
            // 未锁定的先选数字再点格：连续填数，同样不覆盖已填数字
            if canFill(cell, in: s) { applyInput(digit: d, at: cell) }
            selectedCell = cell
            return
        }
        selectedCell = cell
    }

    private func canFill(_ cell: Int, in s: GameSession) -> Bool {
        guard s.initialBoard.values[cell] == 0 else { return false }
        return s.board.values[cell] == 0 || (settings.errorCheck == .realtime && s.isWrong(cell))
    }

    public func selectDigit(_ digit: Int) {
        guard let s = session, s.status == .playing, !s.isCompleted, (1...9).contains(digit) else { return }
        if lockedDigit != nil {
            // 已锁定：同键解锁，异键切换锁定（不直接写盘）。
            if lockedDigit == digit { unlockDigit() } else { lockDigit(digit) }
            return
        }
        if inputMode == .digitFirst || (inputMode == .cellFirst && selectedCell == nil) {
            selectedDigit = digit
            if let cell = selectedCell, session?.board.values[cell] == 0, s.initialBoard.values[cell] == 0 {
                applyInput(digit: digit, at: cell)
            }
            normalizeLockedDigit()
            return
        }
        guard let cell = selectedCell else {
            selectedDigit = digit
            return
        }
        applyInput(digit: digit, at: cell)
    }

    // MARK: - 数字锁（digitFirst 连续填数）
    //
    // 状态机：
    //   unlocked --lockDigit(d)--> locked(d)            （notes 模式自动退出到 digitFirst）
    //   locked(d) --selectDigit(d)--> unlocked          （unlockDigit，退回 cellFirst）
    //   locked(d) --selectDigit(e != d)--> locked(e)
    //   locked(d) --selectCell(空格)--> locked(d) + applyInput(d)（连续填多格）
    //   locked(d) --输入后 d ∈ completedDigits--> 自动 unlockDigit()
    //   locked(d) --toggleNotes/toggleDigitFirst/重开/放弃/新局/结算--> cleared
    //   locked(d) --暂停/继续--> 保持
    //   locked(d) --撤销/重做/擦除/提示--> 保留，但若 d 不在盘面进展中则归一化（完成后自动解锁）

    /// 锁定一个数字进入 digitFirst 连续填数模式。仅进行中且未完成、digit ∈ 1...9 时有效。
    public func lockDigit(_ digit: Int) {
        guard var s = session, s.status == .playing, !s.isCompleted, (1...9).contains(digit) else { return }
        if lockedDigit == digit { return } // 长按已锁定的同一数字：保持锁定（无操作）
        if s.inputMode != .notes {
            s.inputMode = .digitFirst
            modeBeforeNotes = nil
            if s.inputMode != session?.inputMode { session = s }
            inputMode = .digitFirst
        }
        lockedDigit = digit
        selectedDigit = digit
        selectedCell = nil
        Haptics.shared.tap(settings: settings)
        normalizeLockedDigit() // 已完成数字（9 个正确位置均已填）立刻自动解锁
    }

    /// 解除数字锁：回到 cellFirst，清 selectedDigit，保留 selectedCell。
    public func unlockDigit() {
        lockedDigit = nil
        if selectedDigit != nil { selectedDigit = nil }
        if let s = session, s.inputMode == .digitFirst, s.status == .playing, !s.isCompleted {
            inputMode = .cellFirst
            var updated = s
            updated.inputMode = .cellFirst
            session = updated
        } else if inputMode == .digitFirst {
            inputMode = .cellFirst
        }
    }

    /// 统一归一化：若锁定数字已填完（completedDigits）/会话不在 playing/已完成，自动解除锁定，避免键隐藏后卡死。
    private func normalizeLockedDigit() {
        guard let d = lockedDigit else { return }
        let valid = session != nil && session?.status == .playing && !(session?.isCompleted ?? true)
            && (1...9).contains(d) && !(session?.completedDigits.contains(d) ?? false)
        if !valid {
            lockedDigit = nil
            if selectedDigit == d { selectedDigit = nil }
            if inputMode == .digitFirst {
                inputMode = .cellFirst
            }
            if var s = session, s.inputMode == .digitFirst {
                s.inputMode = .cellFirst
                session = s
            }
        }
    }

    /// 棋盘状态发生改变（输入/擦除/撤销/重做/笔记/提示应用）后调用：处理提示卡与数字锁。
    private func sessionDidMutate(clearHint: Bool) {
        if clearHint { dismissHint() }
        normalizeLockedDigit()
    }

    private func applyInput(digit: Int, at cell: Int) {
        guard var s = session, s.status == .playing, !s.isCompleted, (0..<81).contains(cell), !isOutOfMistakes else { return }
        if s.inputMode == .notes {
            let outcome = s.toggleNote(digit: digit, at: cell)
            session = s
            if outcome == .noteToggled {
                sessionDidMutate(clearHint: true)
                persistActiveSave()
            }
            return
        }
        let outcome = s.input(digit: digit, at: cell, settings: settings)
        session = s
        switch outcome {
        case .placedCorrect:
            sessionDidMutate(clearHint: true)
            SoundEffect.shared.play(.place, settings: settings)
            Haptics.shared.tap(settings: settings)
            celebration = Celebration.completion(at: cell, board: s.board, solution: s.solution)
            if celebration != nil { Haptics.shared.success(settings: settings) }
            if s.isCompleted { handleCompletion() } else { persistActiveSave(); reportIfFullButWrong(s) }
        case .placedWrong:
            sessionDidMutate(clearHint: true)
            // 只有实时模式才用声音 / 震动暴露对错。
            if settings.errorCheck == .realtime {
                celebration = Celebration(wrongCell: cell)
                SoundEffect.shared.play(.error, settings: settings)
                Haptics.shared.error(settings: settings)
            } else {
                SoundEffect.shared.play(.place, settings: settings)
                Haptics.shared.tap(settings: settings)
            }
            persistActiveSave()
            reportIfFullButWrong(s)
        case .ignored:
            SoundEffect.shared.play(.tap, settings: settings)
            Haptics.shared.tap(settings: settings)
        case .noteToggled:
            sessionDidMutate(clearHint: true)
            SoundEffect.shared.play(.tap, settings: settings)
            Haptics.shared.tap(settings: settings)
            persistActiveSave()
        }
    }

    private func reportIfFullButWrong(_ s: GameSession) {
        guard settings.errorCheck == .onComplete, !s.board.values.contains(0) else { return }
        flashToast("还有填错的数字，已标红")
    }

    public func eraseSelected() {
        guard let cell = selectedCell, var s = session, s.status == .playing, !s.isCompleted else { return }
        let changed = s.erase(at: cell)
        if changed {
            session = s
            sessionDidMutate(clearHint: true)
            SoundEffect.shared.play(.erase, settings: settings)
            Haptics.shared.tap(settings: settings)
            persistActiveSave()
        } else if s.initialBoard.values[cell] != 0 {
            flashToast("给定数字不可擦除")
        }
    }

    public func undo() {
        guard var s = session, s.undo() else { flashToast("没有可撤回的操作"); return }
        session = s
        sessionDidMutate(clearHint: true)
        SoundEffect.shared.play(.erase, settings: settings)
        persistActiveSave()
    }

    public func redo() {
        guard var s = session, s.redo() else { return }
        session = s
        sessionDidMutate(clearHint: true)
        SoundEffect.shared.play(.place, settings: settings)
        persistActiveSave()
    }

    public func toggleNotesMode() {
        guard var s = session, s.status == .playing, !s.isCompleted else { return }
        // 切换笔记模式时保留数字锁。
        selectedDigit = lockedDigit
        if s.inputMode == .notes {
            s.inputMode = lockedDigit != nil ? .digitFirst : (modeBeforeNotes ?? .cellFirst)
            modeBeforeNotes = nil
        } else {
            modeBeforeNotes = s.inputMode
            s.inputMode = .notes
        }
        session = s
        inputMode = s.inputMode
        normalizeLockedDigit()
    }

    public func toggleDigitFirstMode() {
        guard var s = session, s.status == .playing, !s.isCompleted else { return }
        // 切换输入方式会退出数字锁。
        lockedDigit = nil
        modeBeforeNotes = nil
        if s.inputMode == .notes { return }
        if s.inputMode == .digitFirst {
            s.inputMode = .cellFirst
            selectedDigit = nil
        } else {
            s.inputMode = .digitFirst
        }
        session = s
        inputMode = s.inputMode
        normalizeLockedDigit()
    }

    public func requestAutoNotes() {
        guard var s = session, s.status == .playing, !s.isCompleted else { return }
        let hasExisting = s.notes.contains { $0 != 0 }
        let before = s.undoStack.count
        if hasExisting && settings.oneClickNoteBehavior == .fillMissing {
            _ = s.autoNotes(behavior: .fillMissing, force: true)
        } else if hasExisting {
            _ = s.autoNotes(behavior: .overwrite, force: true)
        } else {
            _ = s.autoNotes(behavior: settings.oneClickNoteBehavior, force: true)
        }
        session = s
        if s.undoStack.count != before { dismissHint() }
        normalizeLockedDigit()
        SoundEffect.shared.play(.place, settings: settings)
        persistActiveSave()
        if hasExisting {
            flashToast("已按设置更新全部合法候选数")
        }
    }

    public func applyAutoNotes(behavior: NoteBehavior) {
        guard var s = session, s.status == .playing, !s.isCompleted else { return }
        let before = s.undoStack.count
        _ = s.autoNotes(behavior: behavior, force: true)
        session = s
        if s.undoStack.count != before { dismissHint() }
        normalizeLockedDigit()
        SoundEffect.shared.play(.place, settings: settings)
        persistActiveSave()
    }

    // MARK: - 提示（次数由 HintPolicy 决定；提示卡常驻）

    /// 请求 1/2/3 级提示。测试阶段不限次数；正式发布每局 3 次（第 4 次被拒绝）。
    public func requestHint(_ level: HintLevel) {
        guard var s = session, s.status == .playing, !s.isCompleted else { return }
        if !s.canRequestHint {
            if let limit = HintPolicy.perGameLimit {
                flashToast("本局提示次数已用完（每局 \(limit) 次）")
            }
            return
        }
        // 有错数时先指出来，不扣提示次数。
        if let wrong = s.firstWrongCell {
            dismissHint()
            selectedCell = wrong
            flashToast("第 \(wrong / 9 + 1) 行第 \(wrong % 9 + 1) 列填错了，改正后再用提示")
            return
        }
        guard let result = s.requestHint(level: level) else {
            flashToast("当前盘面没有可用的逻辑提示步骤")
            return
        }
        if level == .result {
            _ = s.applyHintResult(result)
        }
        session = s
        SoundEffect.shared.play(.hint, settings: settings)
        Haptics.shared.tap(settings: settings)
        normalizeLockedDigit()
        if s.isCompleted { handleCompletion() } else { persistActiveSave() }
        // 提示卡常驻，直到用户关闭或进行棋盘操作；3 级提示自动应用后仍保留卡片供阅读推理。
        showHintBanner(result)
    }

    @Published public var activeHint: HintResult? = nil
    /// 提示讲解进度：0 看区域，1 看关键格，2 看结论。
    @Published public var hintStage: Int = 0
    /// 分步讲解里当前画出几条链线。
    @Published var hintLinks: Int = 0
    @Published public var celebration: Celebration? = nil

    // MARK: 错误次数上限
    static let baseMistakeLimit = 3
    /// 本局通过广告换来的额外次数。
    @Published var bonusMistakes = UserDefaults.standard.integer(forKey: "sudoku.v1.bonusMistakes") {
        didSet { UserDefaults.standard.set(bonusMistakes, forKey: "sudoku.v1.bonusMistakes") }
    }
    var mistakeLimit: Int? {
        guard settings.mistakeLimitEnabled, settings.errorCheck == .realtime else { return nil }
        return Self.baseMistakeLimit + bonusMistakes
    }
    var isOutOfMistakes: Bool {
        guard let limit = mistakeLimit, let s = session, !s.isCompleted else { return false }
        return s.mistakes >= limit
    }
    private var hintTask: Task<Void, Never>? = nil

    /// 展示/替换提示卡：不设自动消失计时器（旧 12 秒自动清空逻辑已移除）。
    private func showHintBanner(_ result: HintResult) {
        hintTask?.cancel()
        hintTask = nil
        hintStage = result.level == .result ? 2 : 0
        activeHint = result
    }

    /// 提示卡「应用这一步」。
    public func applyActiveHint() {
        guard let hint = activeHint, var s = session, s.status == .playing, !s.isCompleted else { return }
        s.applyRevealedHint(hint)
        session = s
        sessionDidMutate(clearHint: true)
        if let p = hint.step.placements.first {
            selectedCell = p.cell
            celebration = Celebration.completion(at: p.cell, board: s.board, solution: s.solution)
        }
        Haptics.shared.tap(settings: settings)
        if s.isCompleted { handleCompletion() } else { persistActiveSave() }
    }

    /// 用户关闭提示卡（X 按钮 / dismissHint）。也可直接写 activeHint = nil。
    public func dismissHint() {
        hintTask?.cancel()
        hintTask = nil
        if activeHint != nil { activeHint = nil }
    }

    // MARK: - 完成结算

    public struct CompletionSummary: Equatable, Identifiable {
        public var id: UUID = UUID()
        public var difficulty: Difficulty
        public var seconds: Int
        public var mistakes: Int
        public var hintsUsed: Int
        public var isNewBest: Bool
        public var mode: GameMode
        public var dailyDate: String?
        public var usedRevealHint: Bool
        public var score: Int
        public var scoreLines: [ScoreLine] = []
    }

    private func handleCompletion() {
        guard let s = session, s.isCompleted else { return }
        let wasCompletedBefore = completionSummary?.mode == s.mode && completionSummary?.dailyDate == s.dailyDate
        _ = wasCompletedBefore
        let beforeBest = stats.stats(for: s.puzzle.difficulty).bestSeconds
        var summary = CompletionSummary(difficulty: s.puzzle.difficulty, seconds: s.elapsedSeconds,
                                        mistakes: s.mistakes, hintsUsed: s.hintsUsed,
                                        isNewBest: false, mode: s.mode, dailyDate: s.dailyDate,
                                        usedRevealHint: s.usedRevealHint, score: 0)
        summary.scoreLines = ScoreRules.breakdown(difficulty: s.puzzle.difficulty, initial: s.initialBoard,
                                                  current: s.board, solution: s.solution,
                                                  mistakes: s.mistakes, hints: s.hintsUsed,
                                                  seconds: s.elapsedSeconds, finished: true)
        summary.score = ScoreRules.total(summary.scoreLines)
        if s.mode == .daily, let date = s.dailyDate {
            let rec = DailyRecord(status: .completed, difficulty: s.puzzle.difficulty,
                                  seconds: s.elapsedSeconds, mistakes: s.mistakes)
            dailyRecords[date] = rec
            repository.saveDailyRecords(dailyRecords)
            // 连胜（仅当天）
            var streak = stats.dailyStreak
            StatsEngine.recordDailyCompletion(dateKey: date, todayKey: todayKey, streak: &streak)
            stats.dailyStreak = streak
        }
        let canRecordBest = !s.usedRevealHint && (beforeBest == nil || s.elapsedSeconds < (beforeBest ?? Int.max))
        StatsEngine.recordCompleted(difficulty: s.puzzle.difficulty, seconds: s.elapsedSeconds,
                                    usedRevealHint: s.usedRevealHint, date: todayKey, stats: &stats,
                                    canRecordBest: canRecordBest)
        summary.isNewBest = canRecordBest
        completionSummary = summary
        lockedDigit = nil
        repository.saveStats(stats)
        persistActiveSave()
        showCompletionSheet = true
        SoundEffect.shared.play(.complete, settings: settings)
        Haptics.shared.success(settings: settings)
        scheduleTimer()
    }

    public func dismissCompletion() {
        showCompletionSheet = false
        if completionSummary?.mode == .normal {
            // 完成后清空当前对局存档，返回首页
            session = nil
            activeSave = nil
            repository.saveGame(nil)
        } else {
            // 每日完成后也清空当前「进行中」对局，回到每日页
            session = nil
            activeSave = nil
            repository.saveGame(nil)
        }
        selectedCell = nil
        selectedDigit = nil
        lockedDigit = nil
        modeBeforeNotes = nil
        inputMode = .cellFirst
        activeHint = nil
        hintTask?.cancel()
        scheduleTimer()
        route = completionSummary?.mode == .daily ? .daily : .home
    }

    public func playAgain() {
        guard let summary = completionSummary else { return }
        // 每日题当天只能完成一次。
        if summary.mode == .daily { dismissCompletion(); return }
        showCompletionSheet = false
        lockedDigit = nil
        modeBeforeNotes = nil
        selectedDigit = nil
        inputMode = .cellFirst
        activeHint = nil
        hintTask?.cancel()
        session = nil
        activeSave = nil
        repository.saveGame(nil)
        startNewGame(difficulty: summary.difficulty)
    }

    // MARK: - 每日挑战

    public func openDaily() {
        dailySelectedDate = todayKey
        dailySelectedDifficulty = dailyDifficultyForSelection
        refreshDailySelectionForDate()
        route = .daily
    }

    /// 根据「今天 / 过去 / 锁定状态」决定默认选中难度。
    public func refreshDailySelectionForDate() {
        let date = dailySelectedDate
        let today = todayKey
        if date == today {
            // 若今天已有「填过数」的锁定难度对局则用该难度；否则回到主力难度
            if let s = session, s.mode == .daily, s.dailyDate == date, !s.isCompleted,
               s.board.string != s.initialBoard.string {
                dailySelectedDifficulty = s.puzzle.difficulty
            } else if let locked = dailyLockedDifficulty(dateKey: date) {
                dailySelectedDifficulty = locked
            } else {
                dailySelectedDifficulty = StatsEngine.mainDifficulty(stats: stats)
            }
        } else {
            dailySelectedDifficulty = StatsEngine.mainDifficulty(stats: stats)
        }
    }

    public var dailyDifficultyForSelection: Difficulty {
        StatsEngine.mainDifficulty(stats: stats)
    }

    public func dailyPuzzle(dateKey: String, difficulty: Difficulty) -> Puzzle? {
        bank.dailyPuzzle(dateKey: dateKey, difficulty: difficulty)
    }

    /// 当前日期是否可自由切换难度。
    public func dailyLockedDifficulty(dateKey: String) -> Difficulty? {
        if let s = session, s.mode == .daily, s.dailyDate == dateKey, !s.isCompleted,
           s.board.string != s.initialBoard.string {
            return s.puzzle.difficulty
        }
        if let a = activeSave, a.mode == GameMode.daily.rawValue, a.dailyDate == dateKey,
           let p = bank.puzzle(id: a.puzzleId) {
            if a.filled != p.initialBoard { return p.difficulty }
        }
        return nil
    }

    public func startDailyGame(dateKey: String, difficulty: Difficulty) {
        if let existing = dailyRecords[dateKey], existing.status == .completed {
            flashToast("这一天的每日挑战已完成")
            return
        }
        guard let puzzle = bank.dailyPuzzle(dateKey: dateKey, difficulty: difficulty) else {
            flashToast("题库中缺少该难度的题目")
            return
        }
        // 覆盖有进度的对局前先确认。
        if let s = session, !s.isCompleted, s.hasBoardProgress {
            pendingDaily = (dateKey, difficulty)
            return
        }
        loadGame(puzzle: puzzle, mode: .daily, dailyDate: dateKey)
        dailySelectedDifficulty = difficulty
        refreshDailySelectionForDate()
        route = .game
    }

    public func confirmDailyReplace() {
        guard let request = pendingDaily else { return }
        pendingDaily = nil
        if let old = session, !old.isCompleted {
            StatsEngine.recordAbandoned(difficulty: old.puzzle.difficulty, stats: &stats)
            repository.saveStats(stats)
        }
        session = nil
        activeSave = nil
        repository.saveGame(nil)
        startDailyGame(dateKey: request.dateKey, difficulty: request.difficulty)
    }

    /// 每日页主按钮：继续或开始。
    public func primaryDailyAction() {
        let date = dailySelectedDate
        if dailyRecords[date]?.status == .completed {
            flashToast("这一天的每日挑战已完成")
            return
        }
        if let s = session, s.mode == .daily, s.dailyDate == date, !s.isCompleted,
           s.hasBoardProgress || s.puzzle.difficulty == dailySelectedDifficulty {
            route = .game
            resume()
            return
        }
        startDailyGame(dateKey: date, difficulty: dailySelectedDifficulty)
    }

    public func dailyRecord(for dateKey: String) -> DailyRecord? { dailyRecords[dateKey] }

    public func dailyStatus(for dateKey: String) -> DailyStatus {
        if dailyRecords[dateKey]?.status == .completed { return .completed }
        if let s = session, s.mode == .daily, s.dailyDate == dateKey, !s.isCompleted,
           s.board.string != s.initialBoard.string { return .inProgress }
        if let a = activeSave, a.mode == GameMode.daily.rawValue, a.dailyDate == dateKey, a.status != "COMPLETED" {
            if let p = bank.puzzle(id: a.puzzleId), a.filled != p.initialBoard { return .inProgress }
        }
        return .notStarted
    }

    public func dailyPlayedSeconds(for dateKey: String) -> Int {
        if let r = dailyRecords[dateKey] { return r.seconds }
        if let s = session, s.mode == .daily, s.dailyDate == dateKey { return s.elapsedSeconds }
        return 0
    }

    public func daysInMonth(of date: Date) -> [Date] {
        let cal = Calendar(identifier: .gregorian)
        guard let range = cal.range(of: .day, in: .month, for: date) else { return [] }
        var comps = cal.dateComponents([.year, .month], from: date)
        comps.day = 1
        guard let first = cal.date(from: comps) else { return [] }
        return range.map { cal.date(byAdding: .day, value: $0 - 1, to: first) ?? first }
    }

    public func completionCountInMonth(_ date: Date, records: [String: DailyRecord]) -> Int {
        let cal = Calendar(identifier: .gregorian)
        let comps = cal.dateComponents([.year, .month], from: date)
        var n = 0
        for (key, rec) in records where rec.status == .completed {
            guard let d = DateKey.date(from: key) else { continue }
            let c = cal.dateComponents([.year, .month], from: d)
            if c.year == comps.year && c.month == comps.month { n += 1 }
        }
        return n
    }

    // MARK: - 统计查询

    public func statsFor(_ difficulty: Difficulty?) -> DifficultyStats {
        if let d = difficulty { return stats.stats(for: d) }
        return stats.all
    }

    public var mainDifficulty: Difficulty { StatsEngine.mainDifficulty(stats: stats) }
    public var suggestedDifficulty: Difficulty? { StatsEngine.suggestedHigherDifficulty(stats: stats) }
    public var currentStreak: Int { StatsEngine.displayedStreak(stats: stats, todayKey: todayKey) }

    // MARK: - 设置变更

    /// 兼容旧调用：仅更新旧存档字段 `settings.hintLimit`，**不再**影响提示次数门禁。
    /// 当前提示策略由 `HintPolicy.stage` 决定；保留此方法只为旧代码/旧 UI 不编译失败。
    public func setHintLimit(_ limit: Int) {
        settings.hintLimit = max(0, min(9, limit))
    }

    // MARK: - Toast

    public func flashToast(_ text: String) {
        toastMessage = text
        toastTask?.cancel()
        toastTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            if !Task.isCancelled { self?.toastMessage = nil }
        }
    }

    // MARK: - 合并同步（预留 CloudKit）

    /// 合并远端数据（统计按去重合并；每日记录与设置合并）。
    public func mergeRemote(stats remoteStats: StatsData, dailyRecords remoteDaily: [String: DailyRecord],
                            settings remoteSettings: AppSettings? = nil) {
        stats = StatsData.merge(stats, remoteStats)
        for (k, v) in remoteDaily {
            if let local = dailyRecords[k], local.status == .completed { continue }
            dailyRecords[k] = v
        }
        if let remoteSettings { settings = remoteSettings }
        repository.saveStats(stats)
        repository.saveDailyRecords(dailyRecords)
    }
}

extension AppModel {
    /// 清空运行时状态（设置页重置数据后调用）。
    public func resetRuntimeState() {
        settings = AppSettings()
        stats = StatsData()
        dailyRecords = [:]
        recentPuzzleIds = []
        seenVariantKeys = []
        seenVariantSet = []
        generatedPuzzles = [:]
        generationTask?.cancel()
        generationTaskID = UUID()
        generationTask = nil
        pendingGenerationDifficulties = []
        isGeneratingPuzzle = false
        pendingDaily = nil
        activeSave = nil
        session = nil
        selectedCell = nil
        selectedDigit = nil
        lockedDigit = nil
        modeBeforeNotes = nil
        inputMode = .cellFirst
        activeHint = nil
        hintTask?.cancel()
        completionSummary = nil
        showCompletionSheet = false
        hasEverStarted = false
        route = .home
        scheduleTimer()
        persistSettings()
        repository.saveStats(stats)
        repository.saveDailyRecords(dailyRecords)
        repository.saveRecentPuzzleIds(recentPuzzleIds)
        repository.saveGame(nil)
    }
}
