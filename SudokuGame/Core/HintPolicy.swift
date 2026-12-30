//
//  HintPolicy.swift
//  SudokuGame / Core
//

#if DEBUG && HINT_PLAYTHROUGH
import Foundation

/// 专项 UI 测试使用固定题和加速讲解，与正式提示流程无关。
enum HintPlaythrough {
    static let isEnabled: Bool = {
        let env = ProcessInfo.processInfo.environment
        return env["SUDOKU_UITEST"] == "1" && env["SUDOKU_HINT_PLAYTHROUGH"] == "1"
    }()
}
#endif
