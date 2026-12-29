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
    public let onSelected: Color
    public let selectedBorder: Color
    public let peerFill: Color
    public let sameDigitFill: Color
    public let sameDigitStroke: Color
    public let noteMatchFill: Color?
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
                 text: UInt32, textSecondary: UInt32, onAccent: UInt32, chainWeak: UInt32,
                 onSelected: UInt32? = nil, selectedBorder: UInt32? = nil,
                 sameDigitStroke: UInt32? = nil, noteMatchFill: UInt32? = nil) {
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
        self.onSelected = c(onSelected ?? onAccent)
        self.selectedBorder = c(selectedBorder ?? onAccent)
        self.peerFill = c(peer)
        self.sameDigitFill = c(same)
        self.sameDigitStroke = c(sameDigitStroke ?? accent)
        self.noteMatchFill = noteMatchFill.map(c)
        self.wrongFill = c(wrongFill)
        self.chainStrong = c(user)
        self.chainWeak = c(chainWeak)
        self.textPrimary = c(text)
        self.textSecondary = c(textSecondary)
        self.onAccent = c(onAccent)
    }

    public static func resolved(palette: ThemePalette, scheme: ColorScheme) -> Palette {
        if scheme == .dark {
            return Palette(
                accent: 0x8BB8F3, user: 0xA6CDFB, note: 0xCED5E0, wrong: 0xFFA0A8, hint: 0xF2C14E,
                background: 0x17191E, surface: 0x22262E, surfaceAlt: 0x2E333D,
                gridLine: 0x56606E, gridStrong: 0x8C98A9,
                selected: 0x344D6B, peer: 0x2B323D, same: 0x285455, wrongFill: 0x51323B,
                text: 0xE7EBF2, textSecondary: 0xBEC6D3, onAccent: 0x131820, chainWeak: 0xF2A65A,
                onSelected: 0xE7EBF2, selectedBorder: 0xA6CDFB, sameDigitStroke: 0x96D1C7, noteMatchFill: 0x96D1C7
            )
        }
        return Palette(
            accent: 0x2563EB, user: 0x2563EB, note: 0x646B78, wrong: 0xCC2F3C, hint: 0xB7791F,
            background: 0xF3F4F7, surface: 0xFFFFFF, surfaceAlt: 0xECEEF3,
            gridLine: 0xE1E1E2, gridStrong: 0x8B8C90,
            selected: 0x2563EB, peer: 0xDEE9FC, same: 0xBED0F9, wrongFill: 0xF7DEE0,
            text: 0x171A21, textSecondary: 0x646B78, onAccent: 0xFFFFFF, chainWeak: 0xC05A10
        )
    }
}
