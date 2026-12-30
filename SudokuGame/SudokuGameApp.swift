//
//  SudokuGameApp.swift
//  SudokuGame
//
//  应用入口：iOS / iPadOS / macOS 共用一套 SwiftUI 代码。
//

import SwiftUI

@main
struct SudokuGameApp: App {
    @StateObject private var model: AppModel

    init() {
        #if DEBUG
        let environment = ProcessInfo.processInfo.environment
        if environment["SUDOKU_UITEST"] == "1" {
            // 进程重启测试独占测试域，其他 UI 测试使用内存存储。
            let store: KeyValueStore
            if let mode = environment["SUDOKU_TEST_RELAUNCH"] {
                let suite = "com.wheat.SudokuGame.UITests.persistence"
                if mode == "reset" { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
                store = UserDefaultsStore(suiteName: suite)
            } else {
                store = MemoryStore()
            }
            let repository = LocalRepository(store: store)
            if environment["SUDOKU_TEST_STATS"] == "1", store is MemoryStore {
                repository.saveStats(.previewRecords)
            }
            if environment["SUDOKU_TEST_DAILY_COMPLETED"] == "1" {
                repository.saveDailyRecords([DateKey.key(for: DailyChallenge.now): DailyRecord(
                    status: .completed, difficulty: .hard, seconds: 493, mistakes: 1)])
            }
            let model = AppModel(repository: repository)
            // 固定首局和备用库存，避免随机选题和开局后触发后台预生成。
            if environment["SUDOKU_TEST_RELAUNCH"] != "restore",
               environment["SUDOKU_TEST_STATS"] != "1", environment["SUDOKU_HINT_PLAYTHROUGH"] != "1" {
                guard let easy = model.bank.puzzle(id: "easy_001_001") else {
                    preconditionFailure("UI 测试缺少入门题 easy_001_001")
                }
                model.generatedPuzzles[.easy] = [easy, easy]
            }
            #if HINT_PLAYTHROUGH
            if HintPlaythrough.isEnabled, let puzzle = model.bank.puzzle(id: "ext_001_001") {
                model.generatedPuzzles[.extreme] = [puzzle]
                model.startNewGame(difficulty: .extreme)
            }
            #endif
            if let name = environment["SUDOKU_TEST_THEME"], let theme = ThemeMode(rawValue: name) {
                model.settings.themeMode = theme
            }
            // 在内存中预置只差一格的真实对局，UI 用例不用逐个点击几十格。
            if environment["SUDOKU_TEST_LAST_CELL"] == "1" {
                model.startNewGame(difficulty: .easy)
                if var game = model.session {
                    let empty = (0..<81).filter { game.initialBoard.values[$0] == 0 }
                    for cell in empty.dropLast() {
                        game.input(digit: Int(game.solution.values[cell]), at: cell, settings: model.settings)
                    }
                    model.session = game
                    model.returnHome()
                }
            }
            _model = StateObject(wrappedValue: model)
            return
        }
        #endif
        _model = StateObject(wrappedValue: AppModel.shared)
    }

    var body: some Scene {
        #if os(macOS)
        // 全局仅维护一局，不允许恢复多个共用同一计时器的窗口。
        Window("数独", id: "game") {
            ContentView().environmentObject(model)
        }
        .defaultLaunchBehavior(.presented)
        .defaultSize(width: 1080, height: 800)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("开始新局（入门）") { SessionStarter.start(difficulty: .easy, model: model) }
                    .keyboardShortcut("n", modifiers: [.command])
            }
            CommandGroup(replacing: .undoRedo) {
                Button("撤回") { model.undo() }.keyboardShortcut("z", modifiers: [.command])
                Button("重做") { model.redo() }.keyboardShortcut("z", modifiers: [.command, .shift])
            }
        }
        #else
        WindowGroup {
            ContentView().environmentObject(model)
        }
        #endif
    }
}
