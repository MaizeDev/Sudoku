import XCTest
@testable import SudokuGame

/// 共享无状态夹具；每个用例独立构建模型和仓库。
class StateTestCase: XCTestCase {
    // 标准 PRD 示例题：唯一解，初始盘面有大量空格。
    private static let initialBoard = "090000600305004080027000000006003079080090000000680030870006000000012000010000025"
    private static let solutionBoard = "498321657365974281127568394256143879783295146941687532872456913539712468614839725"

    func samplePuzzle() -> Puzzle {
        Puzzle(puzzleId: "test_policy_001", difficulty: .easy, score: 120, maxTechnique: "NAKED_SINGLE",
               initialBoard: Self.initialBoard, solutionBoard: Self.solutionBoard)
    }

    /// 不让普通状态用例暗中启动生成器、提示求解器或短消息定时任务。
    @MainActor
    func makeModel(repository: LocalRepository = LocalRepository(store: MemoryStore()),
                   bank: PuzzleBank? = nil, startTimer: Bool = false,
                   monotonicNow: @escaping () -> TimeInterval = { Double(DispatchTime.now().uptimeNanoseconds) / 1e9 }) -> AppModel {
        let model = AppModel(repository: repository, bank: bank ?? PuzzleBank(puzzles: [samplePuzzle()]),
                             startTimer: startTimer, monotonicNow: monotonicNow)
        model.generation.schedule = { _, _, _, _ in {} }
        model.scheduleHintPreparation = { _, _ in nil }
        model.scheduleBannerDismissal = { _, _ in nil }
        return model
    }
}
