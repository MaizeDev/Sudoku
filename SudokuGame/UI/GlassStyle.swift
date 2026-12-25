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
        glassEffect(Glass.regular.tint(tint).interactive(interactive),
                    in: RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}
