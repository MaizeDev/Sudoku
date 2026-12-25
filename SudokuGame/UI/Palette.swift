//
//  Palette.swift
//  SudokuGame / UI
//
//  默认主题的三套旧色板（ocean/paper/midnight，值保持不变）+ 圣诞节 v2「糖果黏土」色板（.christmas）。
//  `.christmas` 不再代表某套玻璃配色，而是整套可爱 3D 主题的调色令牌；`isChristmas` 标志供 ClayStyle / ThemeContainer 判断。
//  色值以 docs/theme/christmas-3d-art-direction.md 与 docs/theme/christmas_3d_contrast.py 为准。
//

import SwiftUI

public struct Palette {
    public let accent: Color
    public let accentSoft: Color
    public let given: Color
    public let user: Color
    public let note: Color
    public let wrong: Color
    public let hint: Color
    public let background: Color
    public let surface: Color
    public let surfaceAlt: Color
    public let gridLine: Color
    public let gridStrong: Color
    public let selectedFill: Color
    public let peerFill: Color
    public let sameDigitFill: Color
    public let wrongFill: Color
    public let chainStrong: Color
    public let chainWeak: Color
    public let textPrimary: Color
    public let textSecondary: Color
    public let onAccent: Color
    /// 仅 `.christmas`（v2 可爱 3D 主题）为 true；旧三套玻璃色板为 false。
    public let isChristmas: Bool

    private init(accent: UInt32, user: UInt32, note: UInt32, wrong: UInt32, hint: UInt32,
                 background: UInt32, surface: UInt32, surfaceAlt: UInt32,
                 gridLine: UInt32, gridStrong: UInt32,
                 selected: UInt32, peer: UInt32, same: UInt32, wrongFill: UInt32,
                 text: UInt32, textSecondary: UInt32, onAccent: UInt32, chainWeak: UInt32,
                 isChristmas: Bool = false) {
        func c(_ hex: UInt32) -> Color {
            Color(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: 1)
        }
        self.accent = c(accent)
        self.accentSoft = c(accent).opacity(0.16)
        self.given = c(text)
        self.user = c(user)
        self.note = c(note)
        self.wrong = c(wrong)
        self.hint = c(hint)
        self.background = c(background)
        self.surface = c(surface)
        self.surfaceAlt = c(surfaceAlt)
        self.gridLine = c(gridLine)
        self.gridStrong = c(gridStrong)
        self.selectedFill = c(selected)
        self.peerFill = c(peer)
        self.sameDigitFill = c(same)
        self.wrongFill = c(wrongFill)
        self.chainStrong = c(user)
        self.chainWeak = c(chainWeak)
        self.textPrimary = c(text)
        self.textSecondary = c(textSecondary)
        self.onAccent = c(onAccent)
        self.isChristmas = isChristmas
    }

    public static func resolved(palette: ThemePalette, scheme: ColorScheme) -> Palette {
        let dark = scheme == .dark
        switch palette {
        case .ocean:
            return dark
                ? Palette(accent: 0x6EA8FF, user: 0x6EA8FF, note: 0x9AA1AE, wrong: 0xFF7A85, hint: 0xF2C14E, background: 0x0F1115, surface: 0x191C22, surfaceAlt: 0x23272F, gridLine: 0x31343A, gridStrong: 0x676A6F, selected: 0x6EA8FF, peer: 0x222B3A, same: 0x3D577F, wrongFill: 0x50333A, text: 0xF2F4F8, textSecondary: 0x9AA1AE, onAccent: 0x0F1115, chainWeak: 0xF2A65A)
                : Palette(accent: 0x2563EB, user: 0x2563EB, note: 0x646B78, wrong: 0xCC2F3C, hint: 0xB7791F, background: 0xF3F4F7, surface: 0xFFFFFF, surfaceAlt: 0xECEEF3, gridLine: 0xE1E1E2, gridStrong: 0x8B8C90, selected: 0x2563EB, peer: 0xEEF3FD, same: 0xBED0F9, wrongFill: 0xF7DEE0, text: 0x171A21, textSecondary: 0x646B78, onAccent: 0xFFFFFF, chainWeak: 0xC05A10)
        case .paper:
            return dark
                ? Palette(accent: 0x7FC8A0, user: 0x7FC8A0, note: 0x98A39B, wrong: 0xFF7A85, hint: 0xF2C14E, background: 0x101311, surface: 0x1A1E1B, surfaceAlt: 0x242A26, gridLine: 0x313532, gridStrong: 0x676B67, selected: 0x7FC8A0, peer: 0x25312A, same: 0x446553, wrongFill: 0x513434, text: 0xEFF3EF, textSecondary: 0x98A39B, onAccent: 0x101311, chainWeak: 0xF2A65A)
                : Palette(accent: 0x2F7D5B, user: 0x2F7D5B, note: 0x69706B, wrong: 0xCC2F3C, hint: 0xB7791F, background: 0xF4F3EE, surface: 0xFFFEFA, surfaceAlt: 0xECEBE4, gridLine: 0xE2E2DE, gridStrong: 0x8F918E, selected: 0x2F7D5B, peer: 0xEEF4ED, same: 0xC1D7CA, wrongFill: 0xF7DDDC, text: 0x1F2421, textSecondary: 0x69706B, onAccent: 0xFFFFFF, chainWeak: 0xC05A10)
        case .midnight:
            return dark
                ? Palette(accent: 0xA99BFF, user: 0xA99BFF, note: 0x9D9AAC, wrong: 0xFF7A85, hint: 0xF2C14E, background: 0x100F15, surface: 0x1B1A23, surfaceAlt: 0x25232F, gridLine: 0x33323A, gridStrong: 0x696870, selected: 0xA99BFF, peer: 0x2B283B, same: 0x57507F, wrongFill: 0x52313B, text: 0xF3F2F8, textSecondary: 0x9D9AAC, onAccent: 0x100F15, chainWeak: 0xF2A65A)
                : Palette(accent: 0x5B46D9, user: 0x5B46D9, note: 0x696678, wrong: 0xCC2F3C, hint: 0xB7791F, background: 0xF4F3F8, surface: 0xFFFFFF, surfaceAlt: 0xEDEBF5, gridLine: 0xE1E1E3, gridStrong: 0x8E8C93, selected: 0x5B46D9, peer: 0xF2F0FC, same: 0xCEC8F4, wrongFill: 0xF7DEE0, text: 0x1C1A27, textSecondary: 0x696678, onAccent: 0xFFFFFF, chainWeak: 0xC05A10)
        case .nord:
            return dark
                ? Palette(accent: 0x88C0D0, user: 0x88C0D0, note: 0xA3AEC2, wrong: 0xFF7A85, hint: 0xF2C14E, background: 0x242933, surface: 0x2E3440, surfaceAlt: 0x3B4252, gridLine: 0x434954, gridStrong: 0x727781, selected: 0x88C0D0, peer: 0x384350, same: 0x546F7C, wrongFill: 0x604551, text: 0xECEFF4, textSecondary: 0xA3AEC2, onAccent: 0x242933, chainWeak: 0xF2A65A)
                : Palette(accent: 0x3B6E8F, user: 0x3B6E8F, note: 0x5B667A, wrong: 0xCC2F3C, hint: 0xB7791F, background: 0xECEFF4, surface: 0xFFFFFF, surfaceAlt: 0xE5E9F0, gridLine: 0xE4E5E6, gridStrong: 0x969AA0, selected: 0x3B6E8F, peer: 0xEFF3F6, same: 0xC4D4DD, wrongFill: 0xF7DEE0, text: 0x2E3440, textSecondary: 0x5B667A, onAccent: 0xFFFFFF, chainWeak: 0xC05A10)
        case .rose:
            return dark
                ? Palette(accent: 0xEBBCBA, user: 0xEBBCBA, note: 0x908CAA, wrong: 0xFF7A85, hint: 0xF2C14E, background: 0x191724, surface: 0x1F1D2E, surfaceAlt: 0x26233A, gridLine: 0x343244, gridStrong: 0x646275, selected: 0xEBBCBA, peer: 0x352E3D, same: 0x756069, wrongFill: 0x553343, text: 0xE0DEF4, textSecondary: 0x908CAA, onAccent: 0x191724, chainWeak: 0xF2A65A)
                : Palette(accent: 0xA8506E, user: 0xA8506E, note: 0x6E6A86, wrong: 0xCC2F3C, hint: 0xB7791F, background: 0xFAF4ED, surface: 0xFFFAF3, surfaceAlt: 0xF2E9E1, gridLine: 0xE5E0DF, gridStrong: 0x9C98A6, selected: 0xA8506E, peer: 0xF8ECE8, same: 0xE5C7CB, wrongFill: 0xF7DAD6, text: 0x3A355A, textSecondary: 0x6E6A86, onAccent: 0xFFFFFF, chainWeak: 0xC05A10)
        case .mocha:
            return dark
                ? Palette(accent: 0xCBA6F7, user: 0xCBA6F7, note: 0x9399B2, wrong: 0xFF7A85, hint: 0xF2C14E, background: 0x181825, surface: 0x1E1E2E, surfaceAlt: 0x313244, gridLine: 0x313244, gridStrong: 0x5D6075, selected: 0xCBA6F7, peer: 0x312D44, same: 0x675782, wrongFill: 0x543443, text: 0xCDD6F4, textSecondary: 0x9399B2, onAccent: 0x181825, chainWeak: 0xF2A65A)
                : Palette(accent: 0x8839EF, user: 0x8839EF, note: 0x6C6F85, wrong: 0xCC2F3C, hint: 0xB7791F, background: 0xEFF1F5, surface: 0xFFFFFF, surfaceAlt: 0xE6E9EF, gridLine: 0xE8E8EC, gridStrong: 0xA6A7B4, selected: 0x8839EF, peer: 0xF5EFFE, same: 0xDBC4FA, wrongFill: 0xF7DEE0, text: 0x4C4F69, textSecondary: 0x6C6F85, onAccent: 0xFFFFFF, chainWeak: 0xC05A10)
        case .gruvbox:
            return dark
                ? Palette(accent: 0xFE9F4D, user: 0xFE9F4D, note: 0xA89984, wrong: 0xFF7A85, hint: 0xF2C14E, background: 0x1D2021, surface: 0x282828, surfaceAlt: 0x3C3836, gridLine: 0x3F3E39, gridStrong: 0x747061, selected: 0xFE9F4D, peer: 0x40352C, same: 0x825A38, wrongFill: 0x5C3C3E, text: 0xFBF1C7, textSecondary: 0xA89984, onAccent: 0x1D2021, chainWeak: 0xF2A65A)
                : Palette(accent: 0xAF4A0C, user: 0xAF4A0C, note: 0x7C6F64, wrong: 0xCC2F3C, hint: 0xB7791F, background: 0xF5EDD6, surface: 0xFDF8E8, surfaceAlt: 0xF0E6C8, gridLine: 0xE4DFD1, gridStrong: 0x9C988F, selected: 0xAF4A0C, peer: 0xF7EAD6, same: 0xE6C4A6, wrongFill: 0xF5D8CC, text: 0x3C3836, textSecondary: 0x7C6F64, onAccent: 0xFFFFFF, chainWeak: 0xC05A10)
        case .christmas:
            // v2「糖果黏土」：单外观（白昼可爱 3D）。light/dark 返回同一套；ThemeContainer 对 .christmas 固定以 light scheme 解析。
            // design-lead 最终 18 入参（docs/theme/christmas-3d-art-direction.md + christmas_3d_contrast.py）。
            // 派生：accentSoft = accent.opacity(0.16)（≈#F8D9D7），given = text，chainStrong = user。
            return Palette(accent: 0xD6294A, user: 0x1262BF, note: 0x586691, wrong: 0xC91F40, hint: 0x955800,
                           background: 0x3A4CB8, surface: 0xFFFBF2, surfaceAlt: 0xEAF2FF,
                           gridLine: 0xC7D3F0, gridStrong: 0x6280D8,
                           selected: 0xD6294A, peer: 0xFFF1D6, same: 0xFFEBC4, wrongFill: 0xFFE0E6,
                           text: 0x27325E, textSecondary: 0x586691, onAccent: 0xFFFFFF, chainWeak: 0xA05E00,
                           isChristmas: true)
        }
    }
}
