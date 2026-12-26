//
//  Palette.swift
//  SudokuGame / UI
//
//  棋盘和界面的浅色、深色配色。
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

    private init(accent: UInt32, user: UInt32, note: UInt32, wrong: UInt32, hint: UInt32,
                 background: UInt32, surface: UInt32, surfaceAlt: UInt32,
                 gridLine: UInt32, gridStrong: UInt32,
                 selected: UInt32, peer: UInt32, same: UInt32, wrongFill: UInt32,
                 text: UInt32, textSecondary: UInt32, onAccent: UInt32, chainWeak: UInt32) {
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
    }

    public static func resolved(palette: ThemePalette, scheme: ColorScheme) -> Palette {
        let dark = scheme == .dark
        return dark
            ? Palette(accent: 0x7DB1FF, user: 0x8ABAFF, note: 0xC3CAD8, wrong: 0xFF8791, hint: 0xF2C14E, background: 0x161A22, surface: 0x222835, surfaceAlt: 0x2D3443, gridLine: 0x454D5E, gridStrong: 0x929BAE, selected: 0x7DB1FF, peer: 0x2C374B, same: 0x45648F, wrongFill: 0x573740, text: 0xE9EDF5, textSecondary: 0xAFB7C6, onAccent: 0x10141C, chainWeak: 0xF2A65A)
            : Palette(accent: 0x2563EB, user: 0x2563EB, note: 0x646B78, wrong: 0xCC2F3C, hint: 0xB7791F, background: 0xF3F4F7, surface: 0xFFFFFF, surfaceAlt: 0xECEEF3, gridLine: 0xE1E1E2, gridStrong: 0x8B8C90, selected: 0x2563EB, peer: 0xEEF3FD, same: 0xBED0F9, wrongFill: 0xF7DEE0, text: 0x171A21, textSecondary: 0x646B78, onAccent: 0xFFFFFF, chainWeak: 0xC05A10)
    }
}
