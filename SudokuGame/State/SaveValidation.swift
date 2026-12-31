import Foundation

extension DateKey {
    static func isValid(_ key: String) -> Bool {
        guard key.utf8.count == 10, let date = date(from: key, timeZone: .gmt) else { return false }
        return self.key(for: date, timeZone: .gmt) == key
    }
}

/// 将通过校验的存档和题目一起交给恢复逻辑，避免重新查题和遍历两份操作栈。
struct ValidatedSave {
    let save: SaveData
    let puzzle: Puzzle

    init?(_ save: SaveData, for puzzle: Puzzle) {
        guard save.isValid(for: puzzle) else { return nil }
        self.save = save
        self.puzzle = puzzle
    }
}

extension SaveData {
    static func isBoard(_ text: String) -> Bool {
        text.utf8.count == 81 && text.utf8.allSatisfy { (48...57).contains($0) }
    }

    func isValid(for source: Puzzle) -> Bool {
        guard schemaVersion == 1, source.schemaVersion == 1, !puzzleId.isEmpty, source.puzzleId == puzzleId,
              Self.isBoard(filled), Self.isBoard(source.initialBoard), Self.isBoard(source.solutionBoard),
              notes.count == 81, notes.allSatisfy({ (0...511).contains($0) }),
              [elapsedSeconds, mistakes, hintsUsed].allSatisfy({ (0...Int(Int32.max)).contains($0) }),
              let status = GameSession.GameStatus(rawValue: status), let mode = GameMode(rawValue: mode),
              GameSession.InputMode(rawValue: inputMode) != nil else { return false }
        switch mode {
        case .normal: guard dailyDate == nil else { return false }
        case .daily: guard let dailyDate, DateKey.isValid(dailyDate) else { return false }
        }
        let initial = Board(string: source.initialBoard)
        let solution = Board(string: source.solutionBoard)
        let current = board
        guard solution.isComplete, (status == .completed) == (current == solution) else { return false }
        for cell in 0..<81 {
            if initial[cell] != 0 && (initial[cell] != solution[cell] || initial[cell] != current[cell]) { return false }
            if current[cell] != 0 && notes[cell] != 0 { return false }
        }
        // 玩家可以填错，不能用 current.isValid 拒绝正常的冲突盘面。
        for stack in [operationStack, redoStack] {
            for op in stack {
                if let digit = op.placedDigit, !(1...9).contains(digit) { return false }
                for change in op.changes {
                    guard (0..<81).contains(change.cell), initial[change.cell] == 0,
                          change.previousValue <= 9, change.newValue <= 9,
                          change.previousNotes <= SudokuConstants.allDigits,
                          change.newNotes <= SudokuConstants.allDigits else { return false }
                }
            }
        }
        return true
    }
}

extension StatsData {
    var hasValidCounters: Bool {
        let safe = 0...(Int.max / 16)
        return safe.contains(dailyStreak.current) && safe.contains(dailyStreak.longest)
            && recentCompleted.allSatisfy { safe.contains($0.seconds) }
            && byDifficulty.values.allSatisfy { s in
                s.completed <= s.started && [s.started, s.completed, s.totalSeconds, s.bestSeconds ?? 0, s.lastSeconds ?? 0].allSatisfy(safe.contains)
            }
    }
}
