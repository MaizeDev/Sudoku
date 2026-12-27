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
    @Published public var session: GameSession? {
        didSet {
            if session?.status != .playing { hintPreparation?.cancel() }
            scheduleTimer()
        }
    }
    @Published public var selectedCell: Int? = nil
    @Published public var selectedDigit: Int? = nil
    @Published public var inputMode: GameSession.InputMode = .cellFirst
    @Published public var isTimerRunning: Bool = false
    @Published public var showCompletionSheet: Bool = false
    @Published public var completionSummary: CompletionSummary? = nil
    @Published public var showResetConfirm: Bool = false
    @Published public var showAbandonConfirm: Bool = false
    @Published public var pendingNewGameDifficulty: Difficulty? = nil
    @Published var recoveryNotice: String?
    @Published public var toastMessage: String? = nil
    @Published public var dailySelectedDate: String = DateKey.key(for: Date())
    @Published public var dailyCalendarMonth: Date = Date()
    @Published public var dailySelectedDifficulty: Difficulty = .easy
    @Published public var seenVariantKeys: [String] = []
    @Published public var generatedPuzzles: [Difficulty: [Puzzle]] = [:]
    @Published public var isGeneratingPuzzle: Bool = false
    let generation = PuzzleGeneration()
    private var pendingGenerationDifficulties: [Difficulty] = []

    /// 开每日题会覆盖未完成对局时，先暂存请求等用户确认。
    @Published public var pendingDaily: (dateKey: String, difficulty: Difficulty)? = nil

    public var dismissOnNextBackground: Bool = false
    /// 数字锁：选中的待填数字（仅 playing 时有效，1...9）。用户可长按/再点解锁。
    @Published public var lockedDigit: Int? = nil
    /// 只记住用户主动选择的输入方式，不保存数字锁临时启用的 digitFirst。
    private var modeBeforeNotes: GameSession.InputMode? = nil

    // MARK: 计时内部状态（单调时钟 anchor + 已累计秒数，Timer 只负责刷新）
    private let monotonicNow: () -> TimeInterval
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
    public init(repository: LocalRepository? = nil, bank: PuzzleBank? = nil, startTimer: Bool = true,
                monotonicNow: @escaping () -> TimeInterval = { Double(DispatchTime.now().uptimeNanoseconds) / 1e9 }) {
        self.monotonicNow = monotonicNow
        self.repository = repository ?? LocalRepository(store: UserDefaultsStore())
        self.bank = bank ?? PuzzleBank.load()
        // 先写入基础值，期间 @Published didSet 触发的 scheduleTimer 会因 session == nil 安全空转。
        self.timerLoopAllowed = startTimer
        self.settings = self.repository.loadSettings()
        self.stats = self.repository.loadStats()
        self.dailyRecords = self.repository.loadDailyRecords()
        self.recentPuzzleIds = self.repository.loadRecentPuzzleIds()
        let save = self.repository.loadSave(bank: self.bank)
        self.activeSave = save
        self.hasEverStarted = save != nil
        // 恢复上次对局（若存在且题库还有该题；已完成的存档不再恢复）
        if let save, save.status != "COMPLETED", let puzzle = save.puzzle ?? self.bank.puzzle(id: save.puzzleId) {
            var restored = GameSession(puzzle: puzzle, save: save, hintLimit: self.settings.hintLimit)
            // 数字锁不持久化；笔记模式要和界面状态一致。
            if restored.inputMode != .notes { restored.inputMode = .cellFirst }
            // 停在首页时不应计时，点「继续游戏」再恢复。
            restored.pause()
            self.session = restored
            self.inputMode = restored.inputMode
        }
        self.dailySelectedDifficulty = StatsEngine.mainDifficulty(stats: self.stats)
        self.seenVariantKeys = self.repository.loadSeenVariantKeys()
        if !self.repository.recoveryMessages.isEmpty {
            self.recoveryNotice = self.repository.recoveryMessages.joined(separator: "\n")
        }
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
        // 完赛赋值也会触发 didSet；在销毁锚点的同一轮结算最后一次 tick 之后的整秒。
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
        if generation.opensGame { cancelGeneration() }
        celebration = nil
        guard session != nil else { return }
        route = .game
        if session?.status == .paused { resume() }
    }

    /// 开始新局（普通模式）。
    /// 取题策略：优先使用后台缓存，否则从同难度题库中尽量避开近期题目。
    /// 若存在未完成对局，会被放弃（统计规则：放弃局不计平均、不计完成）。
    public func startNewGame(difficulty: Difficulty) {
        if let old = session, !old.isCompleted, old.status != .completed {
            StatsEngine.recordAbandoned(difficulty: old.puzzle.difficulty, stats: &stats)
            repository.saveStats(stats)
        }
        // 库存耗尽时允许复用题库；不在主线程循环生成、重评同构变体。
        guard let puzzle = generatedPuzzles[difficulty]?.popLast()
                ?? bank.randomPuzzle(difficulty: difficulty, excluding: Set(recentPuzzleIds)) else {
            beginGeneratedGame(difficulty: difficulty)
            return
        }
        loadGame(puzzle: puzzle, mode: .normal, dailyDate: nil)
        route = .game
        queueFreshPuzzle(difficulty: difficulty)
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

    /// 仅比较最近 300 个原始题面；不把同构但布局不同的题面视为相同。
    private func rememberBoard(_ puzzle: Puzzle) {
        seenVariantKeys.removeAll { $0 == puzzle.initialBoard }
        seenVariantKeys.append(puzzle.initialBoard)
        seenVariantKeys = Array(seenVariantKeys.suffix(300))
        repository.saveSeenVariantKeys(seenVariantKeys)
    }

    public func queueFreshPuzzle(difficulty: Difficulty) {
        guard generatedPuzzles[difficulty, default: []].isEmpty else { return }
        if generation.isRunning {
            if !pendingGenerationDifficulties.contains(difficulty) { pendingGenerationDifficulties.append(difficulty) }
            return
        }
        generate(difficulty, opensGame: false)
    }

    public func beginGeneratedGame(difficulty: Difficulty) {
        pendingGenerationDifficulties = []
        flashToast("正在生成「\(difficulty.displayName)」题目…")
        generate(difficulty, opensGame: true)
    }

    func generate(_ difficulty: Difficulty, opensGame: Bool, budget: TimeInterval = PuzzleFactory.generationBudget) {
        isGeneratingPuzzle = true
        generation.start(difficulty, opensGame: opensGame, budget: budget) { [weak self] result in
            guard let self else { return }
            self.isGeneratingPuzzle = false
            let fresh = result.flatMap { self.seenVariantKeys.contains($0.initialBoard) ? nil : $0 }
            if opensGame {
                if let puzzle = fresh ?? self.bank.randomPuzzle(difficulty: difficulty, excluding: Set(self.recentPuzzleIds)) {
                    self.loadGame(puzzle: puzzle, mode: .normal, dailyDate: nil)
                    self.route = .game
                } else {
                    self.flashToast("该难度暂无库存，生成超时，请重试")
                }
            } else if let fresh {
                self.generatedPuzzles[difficulty] = [fresh]
            }
            // 预生成失败不缓存空值，下次开局直接使用同难度题库。
            while !self.pendingGenerationDifficulties.isEmpty && !self.generation.isRunning {
                self.queueFreshPuzzle(difficulty: self.pendingGenerationDifficulties.removeFirst())
            }
        }
    }

    private func cancelGeneration() {
        generation.cancel()
        pendingGenerationDifficulties = []
        isGeneratingPuzzle = false
    }

    private func loadGame(puzzle: Puzzle, mode: GameMode, dailyDate: String?) {
        if generation.opensGame { cancelGeneration() }
        rememberBoard(puzzle)
        celebration = nil
        activeHint = nil
        var s = GameSession(puzzle: puzzle, mode: mode, dailyDate: dailyDate, hintLimit: settings.hintLimit)
        s.inputMode = .cellFirst
        session = s
        prepareHintsIfNeeded()
        rebindTimerAnchor()
        lockedDigit = nil
        modeBeforeNotes = nil
        activeHint = nil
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
        prepareHintsIfNeeded()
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
        cancelGeneration()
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
        selectedCell = nil
        selectedDigit = nil
        inputMode = .cellFirst
        scheduleTimer()
        route = .home
    }

    public func restartCurrentGame() {
        session?.restart()
        prepareHintsIfNeeded()
        rebindTimerAnchor()
        lockedDigit = nil
        modeBeforeNotes = nil
        selectedDigit = nil
        inputMode = .cellFirst
        selectedCell = nil
        showCompletionSheet = false
        activeHint = nil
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
        if inputMode == .digitFirst {
            selectedDigit = digit
            if let cell = selectedCell, session?.board.values[cell] == 0, s.initialBoard.values[cell] == 0 {
                applyInput(digit: digit, at: cell)
            }
            normalizeLockedDigit()
            return
        }
        guard let cell = selectedCell else { return }
        applyInput(digit: digit, at: cell)
    }

    // MARK: - 数字锁（digitFirst 连续填数）
    //
    // 状态机：
    //   unlocked --lockDigit(d)--> locked(d)            （笔记模式下保留 notes）
    //   locked(d) --selectDigit(d)--> unlocked          （unlockDigit，退回 cellFirst）
    //   locked(d) --selectDigit(e != d)--> locked(e)
    //   locked(d) --selectCell(空格)--> locked(d) + applyInput(d)（连续填多格）
    //   locked(d) --输入后 d ∈ completedDigits--> 自动 unlockDigit()
    //   locked(d) --toggleDigitFirst/重开/放弃/新局/结算--> cleared
    //   locked(d) --切换笔记/暂停/继续--> 保持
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

    public func requestAutoNotes() {
        guard var s = session, s.status == .playing, !s.isCompleted, !isOutOfMistakes else { return }
        s.autoNotes(behavior: settings.oneClickNoteBehavior)
        guard s.notes != session?.notes else { return }
        session = s
        sessionDidMutate(clearHint: true)
        SoundEffect.shared.play(.place, settings: settings)
        Haptics.shared.tap(settings: settings)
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
            modeBeforeNotes = lockedDigit == nil ? s.inputMode : .cellFirst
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
    var mistakeLimit: Int? {
        settings.errorCheck == .realtime ? Self.baseMistakeLimit : nil
    }
    var isOutOfMistakes: Bool {
        guard let limit = mistakeLimit, let s = session, !s.isCompleted else { return false }
        return s.mistakes >= limit
    }
    private var hintPreparation: Task<Void, Never>?

    /// 只在进入对局后预热提示，不在启动或读取存档时阻塞主线程。
    /// 用户先请求提示时，GameSession 可直接从当前候选盘求下一步。
    private func prepareHintsIfNeeded() {
        hintPreparation?.cancel()
        guard let game = session, game.status == .playing, game.solutionSteps == nil else { return }
        let initial = game.initialBoard
        hintPreparation = Task.detached(priority: .utility) { [weak self] in
            let result = HumanSolver.solveFast(initial)
            guard result.solved, !Task.isCancelled else { return }
            await self?.cacheHints(result.steps, for: initial)
        }
    }

    private func cacheHints(_ steps: [SolveStep], for initial: Board) {
        guard !Task.isCancelled, session?.initialBoard == initial, session?.status == .playing else { return }
        // 不能写回任务启动时的旧会话，期间可能已输入、撤回或使用过提示。
        session?.solutionSteps = steps
    }

    /// 展示/替换提示卡：不设自动消失计时器（旧 12 秒自动清空逻辑已移除）。
    private func showHintBanner(_ result: HintResult) {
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

    public func refreshDailySelectionForDate() {
        dailySelectedDifficulty = dailyLockedDifficulty(dateKey: dailySelectedDate) ?? mainDifficulty
    }

    public var dailyDifficultyForSelection: Difficulty {
        StatsEngine.mainDifficulty(stats: stats)
    }

    public func dailyPuzzle(dateKey: String, difficulty: Difficulty) -> Puzzle? {
        bank.dailyPuzzle(dateKey: dateKey, difficulty: difficulty)
    }

    // 存档在初始化时恢复到 session，避免用滞后的 activeSave 再判定一次。
    private func unfinishedDaily(_ date: String) -> GameSession? {
        guard let s = session, s.mode == .daily, s.dailyDate == date, !s.isCompleted else { return nil }
        return s
    }

    public func dailyLockedDifficulty(dateKey: String) -> Difficulty? {
        if let record = dailyRecords[dateKey], record.status == .completed { return record.difficulty }
        guard let s = unfinishedDaily(dateKey), s.hasBoardProgress else { return nil }
        return s.puzzle.difficulty
    }

    public func startDailyGame(dateKey: String, difficulty: Difficulty) {
        if let existing = dailyRecords[dateKey], existing.status == .completed {
            flashToast("这一天的每日挑战已完成")
            return
        }
        if let s = unfinishedDaily(dateKey), s.hasBoardProgress || s.puzzle.difficulty == difficulty {
            dailySelectedDifficulty = s.puzzle.difficulty
            continueGame()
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
        dailySelectedDate = dateKey
        dailySelectedDifficulty = difficulty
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
        startDailyGame(dateKey: dailySelectedDate, difficulty: dailySelectedDifficulty)
    }

    public func dailyRecord(for dateKey: String) -> DailyRecord? { dailyRecords[dateKey] }

    public func dailyStatus(for dateKey: String) -> DailyStatus {
        if dailyRecords[dateKey]?.status == .completed { return .completed }
        return unfinishedDaily(dateKey)?.hasBoardProgress == true ? .inProgress : .notStarted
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

    // MARK: - 本地数据兼容

    /// 保留给旧调用方的本地合并辅助；当前产品不读取或写入远端数据。
    public func mergeLocalCompatibility(stats remoteStats: StatsData, dailyRecords remoteDaily: [String: DailyRecord],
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
        repository.reset()
        recoveryNotice = nil
        settings = AppSettings()
        stats = StatsData()
        dailyRecords = [:]
        recentPuzzleIds = []
        seenVariantKeys = []
        generatedPuzzles = [:]
        cancelGeneration()
        pendingDaily = nil
        activeSave = nil
        session = nil
        selectedCell = nil
        selectedDigit = nil
        lockedDigit = nil
        modeBeforeNotes = nil
        inputMode = .cellFirst
        activeHint = nil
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
