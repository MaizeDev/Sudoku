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
        if ProcessInfo.processInfo.environment["SUDOKU_UITEST"] == "1" {
            // UI 测试使用内存存储 + 内置题库，避免污染真实数据
            _model = StateObject(wrappedValue: AppModel(repository: LocalRepository(store: MemoryStore())))
        } else {
            _model = StateObject(wrappedValue: AppModel.shared)
        }
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(model)
        }
        #if os(macOS)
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
        #endif
    }
}
