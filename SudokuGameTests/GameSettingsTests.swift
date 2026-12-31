import XCTest
import SwiftUI
@testable import SudokuGame

final class GameSettingsTests: StateTestCase {
    func testSettingsDefaultsAndNonDefaultCodableRoundTrip() throws {
        var settings = try JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8))
        XCTAssertEqual(settings.continueCardStyle, .classic)
        XCTAssertEqual(settings.hintLimit, 3)
        XCTAssertTrue(settings.mistakeLimitEnabled)
        settings.continueCardStyle = .unified
        settings.mistakeLimitEnabled = false
        settings.hintLimit = 7
        settings.themeMode = .dark
        let data = try JSONEncoder().encode(settings)
        XCTAssertEqual(try JSONDecoder().decode(AppSettings.self, from: data), settings)
    }

    func testDigitHighlightPersistsAndUnknownStylesPreserveOtherSettings() throws {
        let decoder = JSONDecoder()
        for json in [#"{"soundEnabled":false}"#, #"{"digitHighlight":"future","soundEnabled":false}"#] {
            let settings = try decoder.decode(AppSettings.self, from: Data(json.utf8))
            XCTAssertEqual(settings.digitHighlight, .fill)
            XCTAssertFalse(settings.soundEnabled)
        }
        var settings = AppSettings()
        for style in DigitHighlight.allCases {
            settings.digitHighlight = style
            let data = try JSONEncoder().encode(settings)
            XCTAssertEqual(try decoder.decode(AppSettings.self, from: data), settings)
        }
    }

    // MARK: - 旧存档 / 旧设置兼容

    func testLegacySettingsJSONStillDecodesAndHintLimitKeptForCompat() throws {
        // 旧版完整设置 JSON（含 hintLimit）。
        let legacy = """
        {"oneClickNoteBehavior":"FILL_MISSING","autoClearNotes":false,"soundVolume":0.3,"showBottomKeypad":false,"errorCheck":"REALTIME","hintLimit":9,"soundEnabled":false,"hapticsEnabled":false,"animationsEnabled":true,"reduceMotionFollowsSystem":true,"themeMode":"DARK","palette":"PAPER"}
        """
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data(legacy.utf8))
        XCTAssertEqual(settings.hintLimit, 9, "旧存档 hintLimit 保留兼容")
        XCTAssertEqual(settings.themeMode, .dark)
        XCTAssertEqual(settings.palette, .ocean)
        XCTAssertFalse(settings.soundEnabled)
        let data = try JSONEncoder().encode(settings)
        let saved = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertNil(saved["errorCheck"])
        XCTAssertNil(saved["autoClearNotes"])
        XCTAssertNil(saved["soundVolume"])
        XCTAssertNil(saved["showBottomKeypad"])
        // 回存再读不丢。
        let repo = LocalRepository(store: MemoryStore())
        repo.saveSettings(settings)
        let loaded = repo.loadSettings()
        XCTAssertEqual(loaded, settings)
    }

    // MARK: - 外观设置与旧存档兼容

    func testAppearanceOptionsAndDefaults() {
        XCTAssertEqual(ThemePalette.allCases, [.ocean])
        XCTAssertEqual(ThemePalette.ocean.displayName, "默认配色")
        XCTAssertEqual(ThemeMode.allCases, [.system, .light, .dark])
        let fresh = AppSettings()
        XCTAssertEqual(fresh.palette, .ocean)
        XCTAssertEqual(fresh.themeMode, .system)
    }

    func testRetiredPaletteRestoresLastValidPaletteWithoutReencodingLegacyKeys() throws {
        let json = """
        {"theme":"RETIRED","palette":"RETIRED","lastStandardPalette":"PAPER","themeMode":"DARK","soundEnabled":false}
        """
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))
        XCTAssertEqual(settings.palette, .ocean)
        XCTAssertEqual(settings.themeMode, .dark)
        XCTAssertFalse(settings.soundEnabled)
        let data = try JSONEncoder().encode(settings)
        let saved = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertNil(saved["theme"])
        XCTAssertNil(saved["lastStandardPalette"])
        XCTAssertEqual(try JSONDecoder().decode(AppSettings.self, from: data), settings)
    }

    func testUnknownThemeRawValueFallsBackPerFieldWithoutLosingOtherSettings() throws {
        // 模拟旧版本 App 读到新版本写入的未知主题值 / 未来主题。
        let json = """
        {"soundEnabled":false,"animationsEnabled":false,"errorCheck":"OFF","hintLimit":7,"themeMode":"HALLOWEEN","palette":"VALENTINE","theme":"EASTER","showBottomKeypad":false}
        """
        let decoded = try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.themeMode, .system, "未知模式回落默认")
        XCTAssertEqual(decoded.palette, .ocean, "未知色板回落默认")
        XCTAssertFalse(decoded.soundEnabled, "其余字段不得因主题未知而丢失")
        XCTAssertFalse(decoded.animationsEnabled)
        XCTAssertTrue(decoded.mistakeLimitEnabled)
        XCTAssertEqual(decoded.hintLimit, 7)
    }

    @MainActor
    func testAppearanceChangesPersistAndResetRestoresDefaults() throws {
        let store = MemoryStore()
        let repo = LocalRepository(store: store)
        let model = AppModel(repository: repo, bank: .empty, startTimer: false)
        let defaults = AppSettings()
        XCTAssertEqual(model.settings, defaults)
        model.settings.themeMode = .dark
        model.settings.continueCardStyle = .unified
        let saved = LocalRepository(store: store).loadSettings()
        XCTAssertEqual(saved.themeMode, .dark)
        XCTAssertEqual(saved.continueCardStyle, .unified)
        XCTAssertNotEqual(saved, defaults)
        model.resetRuntimeState()
        XCTAssertEqual(model.settings, defaults)
        // 直接解码，避免把缺失或损坏后的回落值当成成功写回。
        let data = try XCTUnwrap(store.data(forKey: StoreKeys.settings))
        XCTAssertEqual(try JSONDecoder().decode(AppSettings.self, from: data), defaults)
    }

    @MainActor
    func testBoardFocusAndTextContrast() {
        func luminance(_ color: Color) -> Float {
            let c = color.resolve(in: EnvironmentValues())
            XCTAssertEqual(c.opacity, 1, "半透明颜色需先与底色合成")
            return 0.2126 * c.linearRed + 0.7152 * c.linearGreen + 0.0722 * c.linearBlue
        }
        func contrast(_ a: Color, _ b: Color) -> Float {
            let x = luminance(a), y = luminance(b)
            return (max(x, y) + 0.05) / (min(x, y) + 0.05)
        }

        let light = Palette.resolved(palette: .ocean, scheme: .light)
        let p = Palette.resolved(palette: .ocean, scheme: .dark)
        XCTAssertGreaterThan(luminance(light.surface), luminance(p.surface))
        XCTAssertGreaterThanOrEqual(contrast(light.given, light.surface), 4.5)
        XCTAssertGreaterThanOrEqual(contrast(light.onSelected, light.selectedFill), 4.5)
        XCTAssertGreaterThanOrEqual(contrast(light.onSameDigit, light.sameDigitFill), 4.5)

        // 即使不分辨色相，当前格也应比同数格和同行列宫更醒目。
        XCTAssertGreaterThan(luminance(p.selectedFill), luminance(p.sameDigitFill))
        XCTAssertGreaterThanOrEqual(contrast(p.selectedFill, p.sameDigitFill), 3)
        XCTAssertGreaterThan(luminance(p.sameDigitFill), luminance(p.peerFill))
        XCTAssertGreaterThan(luminance(p.peerFill), luminance(p.surface))
        XCTAssertGreaterThanOrEqual(contrast(p.peerFill, p.surface), 1.4)
        XCTAssertGreaterThanOrEqual(contrast(p.onSelected, p.selectedFill), 7)
        XCTAssertGreaterThanOrEqual(contrast(p.selectedBorder, p.selectedFill), 3)
        XCTAssertGreaterThanOrEqual(contrast(p.onSameDigit, p.sameDigitFill), 4.5)
        XCTAssertGreaterThanOrEqual(contrast(p.wrong, p.wrongFill), 4.5)
        for background in [p.surface, p.peerFill, p.hintUnitFill] {
            for foreground in [p.given, p.entry, p.note] {
                XCTAssertGreaterThanOrEqual(contrast(foreground, background), 4.5)
            }
        }
        for selected in [true, false] {
            let match = p.noteMatchColors(selected: selected)
            XCTAssertGreaterThanOrEqual(contrast(match.text, match.fill), 4.5)
            XCTAssertGreaterThanOrEqual(contrast(match.fill, selected ? p.selectedFill : p.peerFill), 3)
        }
    }
}
