//
//  GlassStyle.swift
//  SudokuGame / UI
//
//  iOS 27 液态玻璃：统一的玻璃表面与背景。玻璃需要有色彩可折射，所以背景带柔和光斑。
//

import SwiftUI

/// 全局背景：底色 + 两团主题色光晕。
struct AmbientBackground: View {
    @Environment(\.palette) private var palette

    var body: some View {
        ZStack {
            palette.background
            // 只用一束很淡的强调色，避免两种色相混出脏色
            RadialGradient(colors: [palette.accent.opacity(0.10), .clear],
                           center: .top, startRadius: 0, endRadius: 520)
        }
        .ignoresSafeArea()
    }
}

extension View {
    /// 圆角玻璃表面。tint 用于强调态；interactive 仅给可点击控件。
    func glassSurface(radius: CGFloat = 22, tint: Color? = nil, interactive: Bool = false) -> some View {
        modifier(AdaptiveGlass(radius: radius, tint: tint, interactive: interactive))
    }
}

private struct AdaptiveGlass: ViewModifier {
    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast
    let radius: CGFloat
    let tint: Color?
    let interactive: Bool

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        if opaque || contrast == .increased {
            content.background(tint ?? palette.surface, in: shape)
                .background(palette.surface, in: shape)
                .overlay(shape.strokeBorder(palette.gridStrong, lineWidth: 1).allowsHitTesting(false))
        } else {
            content.glassEffect(Glass.regular.tint(tint).interactive(interactive), in: shape)
        }
    }
}
