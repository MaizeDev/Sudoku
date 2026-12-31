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

    @MainActor
    func makeModel(startTimer: Bool = true, suiteName: String? = nil) -> AppModel {
        let store: KeyValueStore
        if let suiteName, let d = UserDefaults(suiteName: suiteName) {
            d.removePersistentDomain(forName: suiteName)
            store = UserDefaultsStore(suiteName: suiteName)
        } else {
            store = MemoryStore()
        }
        let repo = LocalRepository(store: store)
        let bank = PuzzleBank(puzzles: [samplePuzzle()])
        return AppModel(repository: repo, bank: bank, startTimer: startTimer)
    }
}
