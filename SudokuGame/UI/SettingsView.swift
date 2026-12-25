//
//  SettingsView.swift
//  SudokuGame / UI
//
//  设置：一键笔记行为、自动清笔记、错误检查、提示上限、音效/震动/动画、主题（默认 / 圣诞节）、数据管理。
//

import SwiftUI

public struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showResetConfirm = false

    public init() {}

    public var body: some View {
        Form {
            Section("笔记") {
                Picker("一键笔记行为", selection: Binding(
                    get: { model.settings.oneClickNoteBehavior },
                    set: { model.settings.oneClickNoteBehavior = $0 }
                )) {
                    ForEach(NoteBehavior.allCases, id: \.self) { b in
                        Text(b.displayName).tag(b)
                    }
                }
                .accessibilityIdentifier("settings_note_behavior")
                Toggle("填数后自动清除同行/列/宫笔记", isOn: Binding(
                    get: { model.settings.autoClearNotes },
                    set: { model.settings.autoClearNotes = $0 }
                ))
                .accessibilityIdentifier("settings_auto_clear")
            }

            Section {
                Picker("错误检查", selection: Binding(
                    get: { model.settings.errorCheck },
                    set: { model.settings.errorCheck = $0 }
                )) {
                    ForEach(ErrorCheckMode.allCases, id: \.self) { m in
                        Text(m.displayName).tag(m)
                    }
                }
                .accessibilityIdentifier("settings_error_check")
                // 提示次数策略为只读：由编译期发布阶段 HintPolicy 决定，不在界面里调整。
                LabeledContent("每局提示次数") {
                    Text(HintPolicy.displayText)
                        .foregroundStyle(palette.textSecondary)
                        .accessibilityIdentifier("settings_hint_limit")
                }
            } header: {
                Text("校验与提示")
            } footer: {
                if HintPolicy.stage == .testing {
                    Text("当前为测试阶段：每局提示不限次数，方便完整体验三级提示。正式发布将改为每局 \(HintPolicy.releaseLimit) 次；3 级提示（给结果）视为作弊类操作，使用后本局不刷新最佳时间。")
                } else {
                    Text("正式发布：每局最多 \(HintPolicy.releaseLimit) 次提示。3 级提示（给结果）视为作弊类操作，使用后本局不刷新最佳时间。")
                }
            }

            Section("音效与触觉") {
                Toggle("音效", isOn: Binding(
                    get: { model.settings.soundEnabled },
                    set: { model.settings.soundEnabled = $0 }
                ))
                .accessibilityIdentifier("settings_sound")
                if model.settings.soundEnabled {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("音量")
                            Spacer()
                            Text("\(Int((model.settings.soundVolume * 100).rounded()))%")
                                .foregroundStyle(palette.textSecondary).monospacedDigit()
                        }
                        Slider(value: Binding(
                            get: { model.settings.soundVolume },
                            set: { model.settings.soundVolume = $0 }
                        ), in: 0...1, step: 0.05)
                        .accessibilityIdentifier("settings_volume")
                    }
                }
                #if os(iOS)
                Toggle("震动反馈", isOn: Binding(
                    get: { model.settings.hapticsEnabled },
                    set: { model.settings.hapticsEnabled = $0 }
                ))
                .accessibilityIdentifier("settings_haptics")
                #endif
                Button {
                    SoundEffect.shared.play(.complete, settings: model.settings)
                } label: {
                    Label("试听通关音效", systemImage: "speaker.wave.2.fill")
                }
                .disabled(!model.settings.soundEnabled)
                .accessibilityIdentifier("settings_test_sound")
            }

            Section("动画") {
                Toggle("动画", isOn: Binding(
                    get: { model.settings.animationsEnabled },
                    set: { model.settings.animationsEnabled = $0 }
                ))
                .accessibilityIdentifier("settings_animation")
                Toggle("跟随系统「减少动态效果」", isOn: Binding(
                    get: { model.settings.reduceMotionFollowsSystem },
                    set: { model.settings.reduceMotionFollowsSystem = $0 }
                ))
                .accessibilityIdentifier("settings_reduce_motion")
                Text("动画当前状态：\(effectiveAnimation ? "开启" : "已关闭")")
                    .font(.caption).foregroundStyle(palette.textSecondary)
                #if os(iOS)
                Toggle("底部数字键盘", isOn: Binding(
                    get: { model.settings.showBottomKeypad },
                    set: { model.settings.showBottomKeypad = $0 }
                ))
                #endif
            }

            appearanceSection

            Section("数据") {
                LabeledContent("题库", value: "\(model.bank.puzzles.count) 题")
                LabeledContent("每日完成", value: "\(model.dailyRecords.values.filter { $0.status == .completed }.count) 天")
                LabeledContent("同步", value: "仅本地（预留 CloudKit）")
                if let s = model.session {
                    LabeledContent("当前对局", value: s.mode == .daily ? "每日 \(s.dailyDate ?? "")" : s.puzzle.difficulty.displayName)
                }
                Button(role: .destructive) {
                    showResetConfirm = true
                } label: {
                    Label("重置全部数据", systemImage: "trash")
                }
                .accessibilityIdentifier("settings_reset")
            }

            Section("关于") {
                LabeledContent("版本", value: "1.0.0")
                LabeledContent("面向系统", value: "iOS 27.2 · macOS 27.2")
                Text("广告位已在界面底部预留（AdProvider 协议），当前版本未接入任何广告 SDK。")
                    .font(.caption).foregroundStyle(palette.textSecondary)
            }
        }
        .scrollContentBackground(.hidden)
        .background(AmbientBackground())
        .environment(\.defaultMinListRowHeight, 44)
        #if os(iOS)
        .navigationTitle("设置")
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .confirmationDialog("重置全部数据？", isPresented: $showResetConfirm, titleVisibility: .visible) {
            Button("重置设置、统计、每日记录与当前对局", role: .destructive) {
                resetAll()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("此操作不可撤销，题库本身不受影响。")
        }
    }

    // MARK: 外观（v2：默认 / 圣诞节 两张主题大卡片）

    private var appearanceSection: some View {
        Section {
            if model.settings.theme == .standard {
                Picker("配色", selection: Binding(get: { model.settings.palette },
                                                  set: { model.settings.palette = $0; model.persistSettings() })) {
                    ForEach(ThemePalette.allCases.filter { $0 != .christmas }, id: \.self) {
                        Text($0.displayName).tag($0)
                    }
                }
            }
            ThemePicker(
                current: model.settings.theme,
                defaultSubtitle: "液态玻璃 · \(defaultPaletteTitle)",
                animatesSelection: themeAnimation != nil,
                onSelect: selectTheme
            )
            .padding(.vertical, 4)
            .listRowInsets(EdgeInsets(top: 12, leading: 12, bottom: 12, trailing: 12))
            .listRowBackground(Color.clear)
        } header: {
            Text("外观")
        } footer: {
            Text("切换主题会立即改变整套界面外观。默认主题为液态玻璃风格，圣诞节主题为全新可爱 3D 画风。")
        }
    }

    private var effectiveAnimation: Bool { model.animationsActive }

    /// 默认主题卡片副标题：当前生效的旧色板（未改过设置时即「深海蓝」）。
    private var defaultPaletteTitle: String {
        let p = model.settings.palette
        return p == .christmas ? model.settings.lastStandardPalette.displayName : p.displayName
    }

    private var themeAnimation: Animation? {
        guard model.animationsActive, !reduceMotion else { return nil }
        return .spring(duration: 0.45, bounce: 0.33)
    }

    /// 点选主题卡片：唯一入口走 `model.settings.selectTheme(_:)`（联动 palette / 记住上次默认色板）。
    private func selectTheme(_ newTheme: AppTheme) {
        guard model.settings.theme != newTheme else { return }
        withAnimation(themeAnimation) {
            model.settings.selectTheme(newTheme)
        }
        Haptics.shared.select(settings: model.settings)
    }

    private func resetAll() {
        let store = model.repository.store
        StoreKeys.all.forEach { store.removeObject(forKey: $0) }
        model.flashToast("已重置，正在重新载入…")
        // 延迟后重启到首页（界面状态清空）
        model.resetRuntimeState()
    }
}

// MARK: - 主题选择（v2）

/// 两张主题大卡片：默认（液态玻璃 UI）/ 圣诞节（可爱 3D 画风）。
/// 容器沿用 `settings_palette` 标识；每张卡 `settings_theme_<rawValue>`（DEFAULT / CHRISTMAS）。
private struct ThemePicker: View {
    let current: AppTheme
    let defaultSubtitle: String
    let animatesSelection: Bool
    let onSelect: (AppTheme) -> Void

    private let columns = [
        GridItem(.flexible(), spacing: 14),
        GridItem(.flexible(), spacing: 14)
    ]

    var body: some View {
        LazyVGrid(columns: columns, spacing: 14) {
            ForEach(AppTheme.allCases, id: \.self) { t in
                ThemeChoiceCard(
                    theme: t,
                    subtitle: t == .standard ? defaultSubtitle : "可爱 3D · 雪夜玩具世界",
                    isSelected: current == t,
                    animatesSelection: animatesSelection,
                    onSelect: { onSelect(t) }
                )
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("settings_palette")
        .accessibilityLabel("主题选择")
    }
}

/// 单张主题大卡片：上半是自包含的迷你界面预览，下半是名称 + 副标题；选中时粗描边 + 右上角对勾徽章 + 轻微放大。
private struct ThemeChoiceCard: View {
    @Environment(\.palette) private var palette
    let theme: AppTheme
    let subtitle: String
    let isSelected: Bool
    let animatesSelection: Bool
    let onSelect: () -> Void

    private var isChristmas: Bool { theme == .christmas }
    /// 每张卡自己的强调色：默认卡用当前（默认主题）强调色；圣诞卡固定用糖果红，即使当前是默认主题也能看出它的性格。
    private var accent: Color {
        isChristmas ? ThemeInk.candyRed : palette.accent
    }
    private var name: String {
        isChristmas ? "圣诞节" : "默认"
    }

    var body: some View {
        Button(action: onSelect) {
            VStack(alignment: .leading, spacing: 10) {
                preview
                    .overlay(alignment: .topTrailing) { selectionBadge }
                labels
            }
            .padding(9)
            .glassSurface(radius: 24, tint: isSelected ? accent.opacity(0.14) : nil, interactive: true)
            .overlay {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(isSelected ? accent : palette.gridLine.opacity(0.55), lineWidth: isSelected ? 3 : 1)
            }
            .scaleEffect(isSelected && animatesSelection ? 1.0 : 0.97)
            .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("settings_theme_\(theme.rawValue)")
        .accessibilityLabel(accessibilityText)
        .accessibilityValue(isSelected ? "已选中" : "未选中")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .animation(animatesSelection ? .spring(duration: 0.42, bounce: 0.35) : nil, value: isSelected)
    }

    private var accessibilityText: String {
        isChristmas ? "圣诞节主题，可爱 3D 画风，雪夜玩具世界" : "默认主题，液态玻璃风格，\(subtitle)"
    }

    private var labels: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name)
                .font(.headline.weight(.bold))
                .foregroundStyle(palette.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(subtitle)
                .font(.caption.weight(.medium))
                .foregroundStyle(palette.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.72)
        }
        .padding(.horizontal, 4)
        .padding(.bottom, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// 预览区宽度完全由网格列宽决定：GeometryReader 只接受外部给的列宽，内部装饰一律按该宽度比例绘制，
    /// 避免固定尺寸的雪地/装饰把卡片的 ideal width 撑大（否则圣诞卡会溢出并压到左卡）。
    private var preview: some View {
        GeometryReader { geo in
            ZStack {
                if isChristmas {
                    ChristmasScenePreview(size: geo.size)
                } else {
                    DefaultGlassPreview()
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
        }
        .frame(height: 156)
        .overlay {
            RoundedRectangle(cornerRadius: 17, style: .continuous)
                .strokeBorder(Color.white.opacity(isChristmas ? 0.35 : 0.55), lineWidth: 1)
        }
        .shadow(color: Color.black.opacity(isChristmas ? 0.28 : 0.14), radius: 8, x: 0, y: 5)
        .accessibilityHidden(true)
    }

    private var selectionBadge: some View {
        ZStack {
            if isSelected {
                Circle()
                    .fill(accent)
                    .frame(width: 26, height: 26)
                    .overlay { Circle().strokeBorder(Color.white, lineWidth: 2) }
                    .shadow(color: accent.opacity(0.45), radius: 4, x: 0, y: 2)
                Image(systemName: "checkmark")
                    .font(.system(size: 12, weight: .heavy))
                    .foregroundStyle(Color.white)
                    .transition(.scale(scale: 0.4).combined(with: .opacity))
            } else {
                Circle()
                    .strokeBorder(Color.white.opacity(0.85), lineWidth: 1.6)
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(Color.black.opacity(0.16)))
            }
        }
        .frame(width: 28, height: 28)
        .padding(8)
    }
}

// MARK: - 预览用颜色

/// 预览自包含的取色器（仅本文件可见）。装饰色取自 v2 美术规范，不参与正文。
private enum ThemeInk {
    static func hex(_ h: UInt32, _ opacity: Double = 1) -> Color {
        Color(.sRGB, red: Double((h >> 16) & 0xFF) / 255, green: Double((h >> 8) & 0xFF) / 255, blue: Double(h & 0xFF) / 255, opacity: opacity)
    }
    // 圣诞 v2 黏土材质色
    static let nightTop = hex(0x2B3AA8)
    static let nightMid = hex(0x4F62D8)
    static let nightLow = hex(0x9AD2FF)
    static let skyPale = hex(0xBFE9FF)
    static let cream = hex(0xFFFBF2)
    static let creamDeep = hex(0xFFF4DC)
    static let snowShade = hex(0xB8D4FF)
    static let pineLight = hex(0x54D68C)
    static let pineMid = hex(0x2FA865)
    static let pineDark = hex(0x1B6E48)
    static let redLight = hex(0xFF6B85)
    static let redMid = hex(0xE0325A)
    static let redDark = hex(0xA81C3E)
    static let goldLight = hex(0xFFE08A)
    static let goldMid = hex(0xFFC04A)
    static let goldDark = hex(0xD88A1C)
    static let frost = hex(0x8FD8FF)
    static let candyRed = hex(0xD6294A)
    static let candyBlue = hex(0x1262BF)
    static let candyInk = hex(0x27325E)
    static let mint = hex(0xA9F0CF)
    static let apricot = hex(0xFFE0A8)
    static let lilac = hex(0xE3D1FF)
    // 默认液态玻璃（ocean 浅色）缩影
    static let glassTop = hex(0xEAF2FC)
    static let glassBottom = hex(0xD5E2F4)
    static let oceanBlue = hex(0x1565C0)
    static let oceanInk = hex(0x131A26)
    static let oceanMuted = hex(0x55647A)
    static let oceanWrong = hex(0xC9252D)
    static let oceanHint = hex(0xC77700)
}

// MARK: - 默认主题预览：液态玻璃缩影

private struct DefaultGlassPreview: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [ThemeInk.glassTop, ThemeInk.glassBottom], startPoint: .topLeading, endPoint: .bottomTrailing)
            RadialGradient(colors: [ThemeInk.oceanBlue.opacity(0.30), .clear], center: .topLeading, startRadius: 0, endRadius: 130)
            RadialGradient(colors: [ThemeInk.oceanHint.opacity(0.16), .clear], center: .bottomTrailing, startRadius: 0, endRadius: 130)
            // 光斑折射
            Circle().fill(Color.white.opacity(0.35)).frame(width: 74, height: 74).blur(radius: 14).offset(x: -38, y: 34)
            VStack(alignment: .leading, spacing: 7) {
                glassPill(titleWidth: 34, icon: .play)
                HStack(alignment: .center, spacing: 8) {
                    glassBoardCard
                    Spacer(minLength: 0)
                    VStack(spacing: 4) {
                        glassChip(color: ThemeInk.oceanBlue, width: 30)
                        glassChip(color: ThemeInk.oceanHint, width: 22)
                        glassChip(color: ThemeInk.oceanWrong.opacity(0.85), width: 26)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }

    private enum PillIcon { case play }

    private func glassPill(titleWidth: CGFloat, icon: PillIcon) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "play.fill")
                .font(.system(size: 8, weight: .bold))
                .foregroundStyle(Color.white)
                .frame(width: 16, height: 16)
                .background(Circle().fill(ThemeInk.oceanBlue))
            RoundedRectangle(cornerRadius: 3).fill(Color.white.opacity(0.9)).frame(width: titleWidth, height: 6)
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.system(size: 8, weight: .bold))
                .foregroundStyle(Color.white)
        }
        .padding(.horizontal, 8)
        .frame(height: 30)
        .background(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .fill(LinearGradient(colors: [ThemeInk.oceanBlue.opacity(0.92), ThemeInk.oceanBlue.opacity(0.72)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .shadow(color: ThemeInk.oceanBlue.opacity(0.35), radius: 6, x: 0, y: 3)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .strokeBorder(LinearGradient(colors: [Color.white.opacity(0.75), Color.white.opacity(0.08)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
        }
    }

    private func glassChip(color: Color, width: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 5, style: .continuous)
            .fill(Color.white.opacity(0.55))
            .frame(width: 38, height: 14)
            .overlay(alignment: .leading) {
                Circle().fill(color).frame(width: 8, height: 8).padding(.leading, 4)
            }
            .overlay(alignment: .trailing) {
                RoundedRectangle(cornerRadius: 1.5).fill(ThemeInk.oceanMuted.opacity(0.55)).frame(width: width * 0.36, height: 3).padding(.trailing, 5)
            }
            .overlay {
                RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(Color.white.opacity(0.8), lineWidth: 0.8)
            }
            .shadow(color: Color.black.opacity(0.08), radius: 2, x: 0, y: 1)
    }

    private var glassBoardCard: some View {
        VStack(spacing: 3) {
            ForEach(0..<3, id: \.self) { r in
                HStack(spacing: 3) {
                    ForEach(0..<3, id: \.self) { c in
                        glassCell(row: r, col: c)
                    }
                }
            }
        }
        .padding(6)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(LinearGradient(colors: [Color.white.opacity(0.86), Color.white.opacity(0.58)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .shadow(color: Color.black.opacity(0.14), radius: 6, x: 0, y: 3)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(LinearGradient(colors: [Color.white.opacity(0.95), Color.white.opacity(0.2)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1.2)
        }
    }

    private func glassCell(row: Int, col: Int) -> some View {
        // 和 ocean 浅色色板一致：selected 实心 ocean accent，wrongFill 淡红，user 蓝数字，given 墨色题面。
        let (fill, bar): (Color, Color) = {
            switch (row, col) {
            case (0, 0): return (Color.white.opacity(0.9), ThemeInk.oceanInk)
            case (0, 1): return (Color.white.opacity(0.9), ThemeInk.oceanBlue)
            case (1, 1): return (ThemeInk.oceanBlue, Color.white)
            case (1, 0): return (ThemeInk.hex(0x93BDF4, 0.75), ThemeInk.oceanBlue)
            case (2, 1): return (ThemeInk.hex(0xFBD9DB), ThemeInk.oceanWrong)
            case (2, 2): return (Color.white.opacity(0.9), ThemeInk.oceanBlue)
            default: return (ThemeInk.hex(0xEAF0F8), .clear)
            }
        }()
        return RoundedRectangle(cornerRadius: 4, style: .continuous)
            .fill(fill)
            .frame(width: 17, height: 17)
            .overlay {
                if bar != .clear {
                    RoundedRectangle(cornerRadius: 1.5).fill(bar).frame(width: 7, height: 3)
                }
            }
            .overlay {
                RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(Color.black.opacity(0.05), lineWidth: 0.5)
            }
    }
}

// MARK: - 圣诞节预览：糖果夜空 3D 缩影

private struct ChristmasScenePreview: View {
    /// 由外层 GeometryReader 传入的真实列宽/高度（约 150×156）；所有装饰按它比例定位，不产生固有宽度。
    let size: CGSize
    private var w: CGFloat { max(1, size.width) }
    private var h: CGFloat { max(1, size.height) }

    var body: some View {
        ZStack {
            // 夜空渐变：靛蓝 → 亮蓝紫 → 浅天蓝
            LinearGradient(colors: [ThemeInk.nightTop, ThemeInk.nightMid, ThemeInk.skyPale], startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [ThemeInk.goldLight.opacity(0.55), .clear], center: .topTrailing, startRadius: 0, endRadius: 90)
            snowStars
            // 雪地（圆润雪丘，按宽度比例）
            snowGround
            content
        }
        .frame(width: w, height: h)
        .clipped()
    }

    private var snowStars: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            ZStack {
                ForEach(Array(Self.stars.enumerated()), id: \.offset) { _, s in
                    Circle().fill(s.warm ? ThemeInk.goldLight : Color.white)
                        .opacity(s.o)
                        .frame(width: s.r, height: s.r)
                        .position(x: w * s.x, y: h * s.y)
                }
            }
        }
    }

    private static let stars: [(x: CGFloat, y: CGFloat, r: CGFloat, o: Double, warm: Bool)] = [
        (0.10, 0.14, 2.4, 0.9, false), (0.22, 0.30, 1.6, 0.7, true), (0.36, 0.10, 1.8, 0.85, false),
        (0.50, 0.24, 1.5, 0.6, false), (0.60, 0.12, 2.2, 0.9, true), (0.08, 0.42, 1.4, 0.6, false),
        (0.46, 0.40, 1.3, 0.55, true), (0.30, 0.44, 1.2, 0.5, false)
    ]

    private var snowGround: some View {
        ZStack {
            Ellipse().fill(ThemeInk.snowShade.opacity(0.85)).frame(width: w * 1.12, height: h * 0.30).offset(y: h * 0.27)
            Ellipse().fill(LinearGradient(colors: [Color.white, ThemeInk.hex(0xEAF4FF)], startPoint: .top, endPoint: .bottom)).frame(width: w * 1.04, height: h * 0.26).offset(y: h * 0.22)
        }
        .frame(width: w, height: h)
    }

    private var content: some View {
        HStack(alignment: .bottom, spacing: 0) {
            CreamCandyBoard()
                .rotationEffect(.degrees(-4))
                .offset(y: 2)
            Spacer(minLength: 2)
            VStack(spacing: -4) {
                CuteTree()
            }
            .padding(.trailing, 4)
            .offset(y: 6)
        }
        .padding(.horizontal, max(8, min(14, w * 0.075)))
        .padding(.bottom, 14)
        .frame(width: w, height: h, alignment: .bottom)
        .overlay(alignment: .bottomLeading) {
            CuteGift().offset(x: w * 0.50, y: -10)
        }
    }
}

/// 奶油白圆角小棋盘（糖果黏土数字砖）：demonstrates 圣诞节主题的棋盘质感。
private struct CreamCandyBoard: View {
    private static let tiles: [[(fill: Color, mark: Color, raised: Bool, solid: Bool)]] = [
        [(ThemeInk.hex(0xFFF1D6), ThemeInk.candyInk, true, false), (ThemeInk.candyRed, Color.white, true, true), (Color.white, ThemeInk.candyBlue, true, false)],
        [(ThemeInk.hex(0xFFEBC4), ThemeInk.candyInk, true, false), (ThemeInk.hex(0xFFF1D6), ThemeInk.candyBlue, true, false), (ThemeInk.hex(0xFFE0E6), ThemeInk.hex(0xC91F40), true, false)],
        [(Color.white, ThemeInk.candyInk, true, false), (ThemeInk.hex(0xD8ECFF), ThemeInk.candyBlue, true, false), (ThemeInk.hex(0xFFF1D6), ThemeInk.candyInk, true, false)]
    ]

    var body: some View {
        VStack(spacing: 4) {
            ForEach(0..<3, id: \.self) { r in
                HStack(spacing: 4) {
                    ForEach(0..<3, id: \.self) { c in
                        tile(Self.tiles[r][c])
                    }
                }
            }
        }
        .padding(7)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(LinearGradient(colors: [ThemeInk.cream, ThemeInk.creamDeep], startPoint: .top, endPoint: .bottom))
                .shadow(color: ThemeInk.hex(0x1B2A6B, 0.45), radius: 5, x: 0, y: 4)
        )
        .overlay(alignment: .bottom) {
            // 底部厚度侧壁
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(ThemeInk.hex(0xD9C7A6))
                .frame(height: 7)
                .offset(y: 4)
                .zIndex(-1)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.white.opacity(0.9), lineWidth: 1.2)
        }
    }

    private func tile(_ t: (fill: Color, mark: Color, raised: Bool, solid: Bool)) -> some View {
        RoundedRectangle(cornerRadius: 5, style: .continuous)
            .fill(LinearGradient(colors: [t.fill.opacity(1.0), t.fill.opacity(0.86)], startPoint: .topLeading, endPoint: .bottomTrailing))
            .frame(width: 18, height: 18)
            .overlay {
                RoundedRectangle(cornerRadius: 2).fill(t.mark).frame(width: 8, height: 3.2).opacity(0.92)
            }
            .overlay {
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .strokeBorder(Color.white.opacity(t.solid ? 0.55 : 0.75), lineWidth: 0.9)
            }
            .shadow(color: t.solid ? ThemeInk.redDark.opacity(0.6) : ThemeInk.hex(0x1B2A6B, 0.22), radius: 1, x: 0, y: 1.4)
    }
}

/// 迷你 3D 圣诞树：层叠圆润松枝（渐变 + 高光 + 厚度）+ 发光星星 + 亮面彩球。
private struct CuteTree: View {
    var body: some View {
        VStack(spacing: -7) {
            GlossyStar()
                .frame(width: 16, height: 16)
                .shadow(color: ThemeInk.goldMid.opacity(0.95), radius: 5)
                .padding(.bottom, 1)
                .zIndex(3)
            pineTier(width: 28, height: 22, light: ThemeInk.pineLight, dark: ThemeInk.pineMid, wall: 0x147A4A)
            pineTier(width: 40, height: 28, light: ThemeInk.pineLight, dark: ThemeInk.pineMid, wall: 0x147A4A)
                .padding(.top, -8)
                .zIndex(2)
            pineTier(width: 54, height: 34, light: ThemeInk.pineMid, dark: ThemeInk.pineDark, wall: 0x11543A)
                .padding(.top, -10)
            // 树干
            RoundedRectangle(cornerRadius: 2.5)
                .fill(LinearGradient(colors: [ThemeInk.hex(0xA86B3C), ThemeInk.hex(0x6E4322)], startPoint: .leading, endPoint: .trailing))
                .frame(width: 9, height: 12)
                .padding(.top, -3)
        }
        .overlay(alignment: .bottom) {
            ornaments.padding(.bottom, 22)
        }
        .shadow(color: ThemeInk.hex(0x1B2A6B, 0.5), radius: 4, x: 0, y: 4)
    }

    private func pineTier(width: CGFloat, height: CGFloat, light: Color, dark: Color, wall: UInt32) -> some View {
        ZStack {
            // 厚度侧壁（向下偏移的暗色同形）
            TreeTierShape().fill(ThemeInk.hex(wall)).offset(y: 4.5)
            TreeTierShape()
                .fill(LinearGradient(colors: [light, dark], startPoint: .topLeading, endPoint: .bottomTrailing))
            // 顶部受光高光
            TreeTierShape()
                .fill(LinearGradient(colors: [Color.white.opacity(0.55), Color.white.opacity(0.0)], startPoint: .top, endPoint: .center))
                .padding(3)
            // 雪顶
            TreeTierShape()
                .fill(Color.white.opacity(0.0))
        }
        .frame(width: width, height: height)
    }

    private var ornaments: some View {
        HStack(alignment: .bottom, spacing: 0) {
            ball(6.5, color: ThemeInk.redMid, side: ThemeInk.redLight, deep: ThemeInk.redDark).offset(y: -2)
            Spacer().frame(width: 10)
            ball(7.5, color: ThemeInk.goldMid, side: ThemeInk.goldLight, deep: ThemeInk.goldDark).offset(y: 4)
            Spacer().frame(width: 9)
            ball(6, color: ThemeInk.frost, side: Color.white, deep: ThemeInk.hex(0x4A9BC4)).offset(y: -3)
            Spacer().frame(width: 7)
            ball(5.5, color: ThemeInk.redMid, side: ThemeInk.redLight, deep: ThemeInk.redDark).offset(y: -12)
        }
    }

    private func ball(_ size: CGFloat, color: Color, side: Color, deep: Color) -> some View {
        Circle()
            .fill(RadialGradient(colors: [side, color, deep], center: UnitPoint(x: 0.32, y: 0.28), startRadius: 0.5, endRadius: size))
            .frame(width: size, height: size)
            .overlay(alignment: .topLeading) {
                Circle().fill(Color.white.opacity(0.85)).frame(width: size * 0.3, height: size * 0.3).padding(size * 0.16)
            }
            .shadow(color: Color.black.opacity(0.25), radius: 1, x: 0, y: 1)
    }
}

/// 五角星（圆润）：用于树顶与装饰。
private struct GlossyStar: View {
    var body: some View {
        StarShape()
            .fill(LinearGradient(colors: [ThemeInk.goldLight, ThemeInk.goldMid, ThemeInk.goldDark], startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay {
                StarShape().strokeBorder(Color.white.opacity(0.65), lineWidth: 0.7)
            }
    }
}

private struct TreeTierShape: Shape {
    func path(in rect: CGRect) -> Path {
        // 圆润的三角松枝：顶部小圆弧、两侧外凸、底边略弧。
        let w = rect.width, h = rect.height
        var p = Path()
        p.move(to: CGPoint(x: w * 0.5, y: h * 0.02))
        p.addQuadCurve(to: CGPoint(x: w * 0.96, y: h * 0.86), control: CGPoint(x: w * 0.78, y: h * 0.30))
        p.addQuadCurve(to: CGPoint(x: w * 0.04, y: h * 0.86), control: CGPoint(x: w * 0.5, y: h * 1.14))
        p.addQuadCurve(to: CGPoint(x: w * 0.5, y: h * 0.02), control: CGPoint(x: w * 0.22, y: h * 0.30))
        p.closeSubpath()
        return p
    }
}

private struct StarShape: InsettableShape {
    var insetAmount: CGFloat = 0
    func inset(by amount: CGFloat) -> some InsettableShape { StarShape(insetAmount: insetAmount + amount) }
    func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: insetAmount, dy: insetAmount)
        let cx = r.midX, cy = r.midY
        let outer = min(r.width, r.height) / 2
        let inner = outer * 0.46
        var p = Path()
        for i in 0..<10 {
            let angle = -CGFloat.pi / 2 + CGFloat(i) * CGFloat.pi / 5
            let radius = i % 2 == 0 ? outer : inner
            let pt = CGPoint(x: cx + cos(angle) * radius, y: cy + sin(angle) * radius)
            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        p.closeSubpath()
        return p
    }
}

/// 迷你礼物盒：红/金配色，3D 面明暗 + 十字丝带 + 顶部蝴蝶结。
private struct CuteGift: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 3)
                .fill(LinearGradient(colors: [ThemeInk.redLight, ThemeInk.redMid, ThemeInk.redDark], startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 26, height: 24)
                .shadow(color: ThemeInk.hex(0x1B2A6B, 0.45), radius: 3, x: 0, y: 3)
            // 盒盖
            RoundedRectangle(cornerRadius: 2.5)
                .fill(LinearGradient(colors: [ThemeInk.redLight, ThemeInk.redMid], startPoint: .top, endPoint: .bottom))
                .frame(width: 30, height: 9)
                .offset(y: -11)
            // 竖向丝带
            RoundedRectangle(cornerRadius: 1.2).fill(ThemeInk.goldMid).frame(width: 5, height: 24).offset(y: 0)
            RoundedRectangle(cornerRadius: 1.2).fill(ThemeInk.goldLight).frame(width: 5, height: 9).offset(y: -11)
            // 蝴蝶结
            HStack(spacing: -1) {
                Ellipse().fill(ThemeInk.goldLight).frame(width: 8, height: 5).rotationEffect(.degrees(-24))
                Ellipse().fill(ThemeInk.goldMid).frame(width: 8, height: 5).rotationEffect(.degrees(24))
            }
            .offset(y: -17)
        }
        .frame(width: 30, height: 34)
    }
}

private extension StoreKeys {
    static let all = [settings, save, stats, dailyRecords, recentPuzzleIds, seenVariantKeys, syncUpdatedAt]
}
