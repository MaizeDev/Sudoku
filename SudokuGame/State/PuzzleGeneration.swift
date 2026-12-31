import Foundation

/// 同一时间最多一项生成请求。截止任务不等待求解器退出，迟到的结果由请求 ID 丢弃。
@MainActor
final class PuzzleGeneration {
    typealias Finish = @MainActor @Sendable (Puzzle?) -> Void
    typealias Cancel = @MainActor () -> Void

    var now: () -> ContinuousClock.Instant = { .now }
    // 统一调度同一截止时间的 worker 和看门狗。回调须在调度返回之后交付。
    var schedule: (Difficulty, Bool, ContinuousClock.Instant, @escaping Finish) -> Cancel = {
        difficulty, opensGame, deadline, finish in
        let watchdog = Task { @MainActor in
            try? await Task.sleep(until: deadline, clock: .continuous)
            if !Task.isCancelled { finish(nil) }
        }
        let worker = Task.detached(priority: opensGame ? .userInitiated : .background) {
            let puzzle = PuzzleFactory.generate(difficulty: difficulty, seed: .random(in: .min ... .max), deadline: deadline)
            if !Task.isCancelled { await finish(puzzle) }
        }
        return {
            worker.cancel()
            watchdog.cancel()
        }
    }

    private var cancelJobs: Cancel?
    private var requestID: UUID?
    private(set) var opensGame = false
    private(set) var samples: [(milliseconds: Double, usedFallback: Bool)] = []
    var isRunning: Bool { requestID != nil }

    func cancel() {
        requestID = nil
        opensGame = false
        cancelJobs?()
        cancelJobs = nil
    }

    func start(_ difficulty: Difficulty, opensGame: Bool,
               budget: Double = PuzzleFactory.generationBudget,
               completion: @escaping @MainActor (Puzzle?) -> Void) {
        cancel()
        let id = UUID()
        requestID = id
        self.opensGame = opensGame
        let start = now()
        let deadline = PuzzleFactory.deadline(from: start, timeout: budget)
        let finish: Finish = { [weak self] puzzle in
            guard let self, self.requestID == id else { return }
            self.cancel()
            let now = self.now()
            let result = now < deadline ? puzzle : nil
            let elapsed = start.duration(to: now).components
            self.samples.append((Double(elapsed.seconds) * 1000 + Double(elapsed.attoseconds) / 1e15, result == nil))
            if self.samples.count > 1000 { self.samples.removeFirst() }
            completion(result)
        }
        cancelJobs = schedule(difficulty, opensGame, deadline, finish)
    }
}
