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
            if environment["SUDOKU_TEST_DAILY_COMPLETED"] == "1" {
                repository.saveDailyRecords([DateKey.key(for: Date()): DailyRecord(
                    status: .completed, difficulty: .hard, seconds: 493, mistakes: 1)])
            }
            _model = StateObject(wrappedValue: AppModel(repository: repository))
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
