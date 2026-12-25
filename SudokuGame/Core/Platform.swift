//
//  Platform.swift
//  SudokuGame
//
//  跨平台小工具：减少 iOS / macOS 条件编译散落各处。
//

import SwiftUI
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

enum Platform {
    static var isReduceMotionEnabled: Bool {
        #if os(iOS)
        return UIAccessibility.isReduceMotionEnabled
        #elseif os(macOS)
        return NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        #else
        return false
        #endif
    }

    static var isPad: Bool {
        #if os(iOS)
        return UIDevice.current.userInterfaceIdiom == .pad
        #else
        return false
        #endif
    }
}

extension AppModel {
    /// 由设置与系统「减少动态效果」共同决定动画是否生效。
    var animationsActive: Bool {
        if settings.reduceMotionFollowsSystem && Platform.isReduceMotionEnabled { return false }
        return settings.animationsEnabled
    }
}
