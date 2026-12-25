//
//  Theme.swift
//  SudokuGame / UI
//
//  主题容器与通用修饰器（色板见 Palette.swift）。
//

import SwiftUI

/// 环境值：当前色板。
private struct PaletteKey: EnvironmentKey {
    static let defaultValue = Palette.resolved(palette: .ocean, scheme: .light)
}
public extension EnvironmentValues {
    var palette: Palette {
        get { self[PaletteKey.self] }
        set { self[PaletteKey.self] = newValue }
    }
}

/// 环境值：当前是否圣诞主题（v2）。`.default` 为 false；`.christmas` 为 true，供 ClayStyle / 页面做主题分支。
private struct IsChristmasThemeKey: EnvironmentKey {
    static let defaultValue = false
}
public extension EnvironmentValues {
    var isChristmasTheme: Bool {
        get { self[IsChristmasThemeKey.self] }
        set { self[IsChristmasThemeKey.self] = newValue }
    }
}

public struct ThemeContainer<Content: View>: View {
    @Environment(\.colorScheme) private var colorScheme
    @EnvironmentObject private var model: AppModel
    private let content: Content

    public init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    /// v2：`.christmas` 固定浅色方案（亮蓝夜空背景 + 奶油卡片 + 深色文字），保证系统控件与 SwiftUI 默认文字可读；
    /// `.standard` 完全沿用原有 themeMode（system/light/dark）逻辑。
    private var resolvedScheme: ColorScheme? {
        switch model.settings.theme {
        case .christmas:
            return .light
        case .standard:
            switch model.settings.themeMode {
            case .system: return nil
            case .light: return .light
            case .dark, .christmas: return .dark
            }
        }
    }

    /// `.standard` 使用原有 palette；`.christmas` 一律用 `.christmas` 色板（即使旧存档字段不一致）。
    private var effectivePalette: ThemePalette { model.settings.activePalette }

    private var isChristmas: Bool { model.settings.theme == .christmas }

    public var body: some View {
        let scheme = resolvedScheme ?? colorScheme
        let palette = Palette.resolved(palette: effectivePalette, scheme: scheme)
        content
            .environment(\.palette, palette)
            .environment(\.isChristmasTheme, isChristmas)
            .tint(palette.accent)
            .foregroundStyle(palette.textPrimary)
            .background(AmbientBackground().environment(\.palette, palette))
            .preferredColorScheme(resolvedScheme)
            // 过渡只在「进入/离开圣诞节主题」时启用；默认主题内部（明暗/旧色板）行为完全不变。
            .animation(isChristmasCrossfade ? .easeInOut(duration: 0.35) : nil, value: isChristmas)
    }

    /// 仅在圣诞主题外观生效时做交叉淡入（切入/切出）；默认主题内部（明暗/旧色板）行为完全不变。
    private var isChristmasCrossfade: Bool { isChristmas }
}

/// 跨平台圆角卡片背景。
public struct CardBackground: ViewModifier {
    @Environment(\.palette) private var palette
    var radius: CGFloat = 16
    var fill: Color? = nil
    public func body(content: Content) -> some View {
        content
            .padding(14)
            .glassSurface(radius: radius, tint: fill)
    }
}

public extension View {
    func card(radius: CGFloat = 16, fill: Color? = nil) -> some View {
        modifier(CardBackground(radius: radius, fill: fill))
    }
}

/// 时间格式：mm:ss 或 h:mm:ss。
public enum TimeText {
    public static func format(_ seconds: Int) -> String {
        let s = max(0, seconds)
        let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%02d:%02d", m, sec)
    }
}

/// 二级页面统一返回首页按钮（NavigationStack 根视图使用）。
public struct HomeBackToolbar: ViewModifier {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var palette
    public func body(content: Content) -> some View {
        content.toolbar {
            #if os(iOS)
            ToolbarItem(placement: .topBarLeading) { backButton }
            #else
            ToolbarItem(placement: .navigation) { backButton }
            #endif
        }
    }

    private var backButton: some View {
        Button {
            model.route = .home
        } label: {
            Label("首页", systemImage: "chevron.left")
                .labelStyle(.titleAndIcon)
        }
        .accessibilityIdentifier("nav_home")
    }
}

public extension View {
    func homeBackToolbar() -> some View { modifier(HomeBackToolbar()) }
}
