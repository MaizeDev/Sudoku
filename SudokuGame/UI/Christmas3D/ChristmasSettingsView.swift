//
//  ChristmasSettingsView.swift
//  SudokuGame / UI / Christmas3D
//
//  圣诞主题的「设置」页：真正的 Clay 重设计（不是原 Form 套夜空底）。
//  夜空渐变顶 + 白字大标题「设置」+ 奶油 clay 分组大卡片；Toggle/Picker 保持系统控件（tint 糖果红/海军蓝），
//  每行仍带原 accessibilityIdentifier；主题两张卡：默认（浅蓝玻璃缩影）/ 圣诞节（3D 缩略场景），
//  点击走 model.settings.selectTheme(.standard/.christmas)（联动 palette / 记住上次默认色板）+ 动画 + 触觉。
//

import SwiftUI

public struct ChristmasSettingsView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showResetConfirm = false

    public init() {}

    private var effectiveAnimation: Bool { model.animationsActive }

    private var themeAnimation: Animation? {
        guard model.animationsActive, !reduceMotion else { return nil }
        return .spring(duration: 0.45, bounce: 0.33)
    }

    public var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 14) {
                header
                notesSection
                checkSection
                soundSection
                animationSection
                appearanceSection
                dataSection
                aboutSection
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 112)
            .frame(maxWidth: 620)
            .frame(maxWidth: .infinity)
        }
        .background {
            ZStack(alignment: .top) {
                ChristmasSkyBackground(showsSnow: false, animates: false)
                // 顶部夜空区深一些，内容区用浅天蓝兜底（卡片是奶油色）。
                LinearGradient(stops: [
                    .init(color: ClayInk.nightTop.opacity(0.98), location: 0.0),
                    .init(color: ClayInk.nightMid.opacity(0.92), location: 0.12),
                    .init(color: Color(hex: 0x9CC4F7).opacity(0.85), location: 0.24),
                    .init(color: Color(hex: 0xC9E6FF).opacity(0.96), location: 0.40)
                ], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            }
        }
        .confirmationDialog("重置全部数据？", isPresented: $showResetConfirm, titleVisibility: .visible) {
            Button("重置设置、统计、每日记录与当前对局", role: .destructive) { resetAll() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("此操作不可撤销，题库本身不受影响。")
        }
    }

    // MARK: 头部

    private var header: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle().fill(ClayInk.skyWall).frame(width: 46, height: 46).offset(y: 4)
                Circle().fill(LinearGradient(colors: [ClayInk.skyLight, ClayInk.skyDeep], startPoint: .top, endPoint: .bottom)).frame(width: 46, height: 46)
                Image(systemName: "gearshape.fill").font(.system(size: 20, weight: .black)).foregroundStyle(ClayInk.text)
            }
            .frame(width: 46, height: 50)
            Text("设置")
                .font(.system(size: 32, weight: .heavy, design: .rounded))
                .foregroundStyle(.white)
                .shadow(color: ClayInk.navyDeep.opacity(0.45), radius: 0, y: 2)
            Spacer()
            HStack(spacing: 4) {
                ClayStarGlyph(color: Color(hex: 0xFFC83D)).font(.footnote)
                Text("圣诞节 3D").font(.caption.weight(.heavy)).foregroundStyle(.white)
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(Capsule().fill(.white.opacity(0.16)))
        }
        .padding(.top, 8)
    }

    // MARK: 分组外壳

    private func sectionCard<Content: View>(_ title: String, systemImage: String, pastel: Color, pastelDeep: Color, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                ClayPastelBadge(systemName: systemImage, fill: pastel, deep: pastelDeep, size: 30, iconColor: ClayInk.text)
                Text(title)
                    .font(.system(size: 17, weight: .heavy, design: .rounded))
                    .foregroundStyle(ClayInk.text)
                Spacer()
            }
            content()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .claySurface(radius: 26)
    }

    private func rowLabel(_ title: String, systemImage: String? = nil) -> some View {
        HStack(spacing: 6) {
            if let systemImage {
                Image(systemName: systemImage).font(.caption.weight(.bold)).foregroundStyle(ClayInk.red).frame(width: 18)
            }
            Text(title).font(.system(.subheadline, design: .rounded).weight(.semibold)).foregroundStyle(ClayInk.text)
        }
    }

    private func footnoteText(_ text: String) -> some View {
        Text(text)
            .font(.caption.weight(.medium))
            .foregroundStyle(ClayInk.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// 行间分隔线（浅冰蓝）。
    private var rowDivider: some View {
        Rectangle().fill(ClayInk.iceWall.opacity(0.55)).frame(height: 1).padding(.vertical, 2)
    }

    // MARK: 笔记

    private var notesSection: some View {
        sectionCard("笔记", systemImage: "pencil.tip.crop.circle.fill", pastel: ClayInk.mint, pastelDeep: ClayInk.mintDeep) {
            rowLabel("一键笔记行为", systemImage: "square.and.pencil")
            Picker("一键笔记行为", selection: Binding(
                get: { model.settings.oneClickNoteBehavior },
                set: { model.settings.oneClickNoteBehavior = $0 }
            )) {
                ForEach(NoteBehavior.allCases, id: \.self) { b in
                    Text(b.displayName).tag(b)
                }
            }
            .pickerStyle(.menu)
            .tint(ClayInk.navy)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityIdentifier("settings_note_behavior")
            rowDivider
            Toggle(isOn: Binding(
                get: { model.settings.autoClearNotes },
                set: { model.settings.autoClearNotes = $0 }
            )) {
                rowLabel("填数后自动清除同行/列/宫笔记", systemImage: "eraser.fill")
            }
            .tint(ClayInk.red)
            .accessibilityIdentifier("settings_auto_clear")
        }
    }

    // MARK: 校验与提示

    private var checkSection: some View {
        sectionCard("校验与提示", systemImage: "checkmark.shield.fill", pastel: ClayInk.skyPastel, pastelDeep: Color(hex: 0x2E7BD6)) {
            rowLabel("错误检查", systemImage: "exclamationmark.triangle.fill")
            Picker("错误检查", selection: Binding(
                get: { model.settings.errorCheck },
                set: { model.settings.errorCheck = $0 }
            )) {
                ForEach(ErrorCheckMode.allCases, id: \.self) { m in
                    Text(m.displayName).tag(m)
                }
            }
            .pickerStyle(.menu)
            .tint(ClayInk.navy)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityIdentifier("settings_error_check")
            rowDivider
            HStack {
                rowLabel("每局提示次数", systemImage: "lightbulb.fill")
                Spacer()
                Text(HintPolicy.displayText)
                    .font(.system(.subheadline, design: .rounded).weight(.heavy))
                    .foregroundStyle(ClayInk.textSecondary)
                    .accessibilityIdentifier("settings_hint_limit")
            }
            footnoteText(HintPolicy.stage == .testing
                         ? "当前为测试阶段：每局提示不限次数，方便完整体验三级提示。正式发布将改为每局 \(HintPolicy.releaseLimit) 次；3 级提示（给结果）视为作弊类操作，使用后本局不刷新最佳时间。"
                         : "正式发布：每局最多 \(HintPolicy.releaseLimit) 次提示。3 级提示（给结果）视为作弊类操作，使用后本局不刷新最佳时间。")
        }
    }

    // MARK: 音效与触觉

    private var soundSection: some View {
        sectionCard("音效与触觉", systemImage: "speaker.wave.2.fill", pastel: ClayInk.apricot, pastelDeep: ClayInk.apricotDeep) {
            Toggle(isOn: Binding(
                get: { model.settings.soundEnabled },
                set: { model.settings.soundEnabled = $0 }
            )) {
                rowLabel("音效", systemImage: "music.note")
            }
            .tint(ClayInk.red)
            .accessibilityIdentifier("settings_sound")
            if model.settings.soundEnabled {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        rowLabel("音量", systemImage: "speaker.wave.1.fill")
                        Spacer()
                        Text("\(Int((model.settings.soundVolume * 100).rounded()))%")
                            .font(.system(.subheadline, design: .rounded).weight(.heavy).monospacedDigit())
                            .foregroundStyle(ClayInk.text)
                    }
                    Slider(value: Binding(
                        get: { model.settings.soundVolume },
                        set: { model.settings.soundVolume = $0 }
                    ), in: 0...1, step: 0.05)
                    .tint(ClayInk.red)
                    .accessibilityIdentifier("settings_volume")
                }
            }
            #if os(iOS)
            Toggle(isOn: Binding(
                get: { model.settings.hapticsEnabled },
                set: { model.settings.hapticsEnabled = $0 }
            )) {
                rowLabel("震动反馈", systemImage: "iphone.radiowaves.left.and.right")
            }
            .tint(ClayInk.red)
            .accessibilityIdentifier("settings_haptics")
            #endif
            Button {
                SoundEffect.shared.play(.complete, settings: model.settings)
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "speaker.wave.2.fill").font(.subheadline.weight(.heavy))
                    Text("试听通关音效").font(.system(.subheadline, design: .rounded).weight(.heavy))
                }
                .foregroundStyle(model.settings.soundEnabled ? ClayInk.text : ClayInk.textSecondary.opacity(0.55))
                .frame(maxWidth: .infinity)
                .frame(height: 42)
                .background {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(model.settings.soundEnabled ? ClayInk.ice : ClayInk.ice.opacity(0.5))
                }
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.white.opacity(0.7), lineWidth: 1))
            }
            .buttonStyle(ClayPressStyle(scale: 0.97, enabled: model.settings.soundEnabled))
            .disabled(!model.settings.soundEnabled)
            .accessibilityIdentifier("settings_test_sound")
        }
    }

    // MARK: 动画

    private var animationSection: some View {
        sectionCard("动画", systemImage: "sparkles", pastel: ClayInk.lilac, pastelDeep: ClayInk.lilacDeep) {
            Toggle(isOn: Binding(
                get: { model.settings.animationsEnabled },
                set: { model.settings.animationsEnabled = $0 }
            )) {
                rowLabel("动画", systemImage: "wand.and.stars")
            }
            .tint(ClayInk.red)
            .accessibilityIdentifier("settings_animation")
            Toggle(isOn: Binding(
                get: { model.settings.reduceMotionFollowsSystem },
                set: { model.settings.reduceMotionFollowsSystem = $0 }
            )) {
                rowLabel("跟随系统「减少动态效果」", systemImage: "accessibility")
            }
            .tint(ClayInk.red)
            .accessibilityIdentifier("settings_reduce_motion")
            HStack(spacing: 8) {
                Image(systemName: effectiveAnimation ? "sparkles" : "moon.zzz.fill")
                    .font(.caption.weight(.bold)).foregroundStyle(effectiveAnimation ? ClayInk.mintDeep : ClayInk.textSecondary)
                Text("动画当前状态：\(effectiveAnimation ? "开启" : "已关闭")")
                    .font(.caption.weight(.heavy)).foregroundStyle(ClayInk.textSecondary)
                Spacer()
                Text(effectiveAnimation ? "3D 场景会动起来" : "场景为静态 3D 单帧")
                    .font(.caption2.weight(.semibold)).foregroundStyle(ClayInk.textSecondary)
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(ClayInk.ice.opacity(0.75)))
            #if os(iOS)
            rowDivider
            Toggle(isOn: Binding(
                get: { model.settings.showBottomKeypad },
                set: { model.settings.showBottomKeypad = $0 }
            )) {
                rowLabel("底部数字键盘", systemImage: "rectangle.bottomthird.inset.filled")
            }
            .tint(ClayInk.red)
            .accessibilityIdentifier("settings_keypad")
            #endif
        }
    }

    // MARK: 外观 · 主题（两张卡）

    private var appearanceSection: some View {
        sectionCard("外观 · 主题", systemImage: "paintpalette.fill", pastel: ClayInk.strawberry, pastelDeep: ClayInk.strawberryDeep) {
            HStack(alignment: .top, spacing: 10) {
                themeCard(.standard)
                themeCard(.christmas)
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("settings_palette")
            .accessibilityLabel("主题选择")
            footnoteText("切换主题会立即改变整套界面外观。默认主题为液态玻璃风格，圣诞节主题为全新可爱 3D 画风。")
        }
    }

    private func themeCard(_ theme: AppTheme) -> some View {
        let selected = model.settings.theme == theme
        let isXmas = theme == .christmas
        let accent = isXmas ? ClayInk.red : Color(hex: 0x1565C0)
        let name = isXmas ? "圣诞节" : "默认"
        let subtitle = isXmas ? "可爱 3D · 雪夜玩具世界" : "液态玻璃 · \(defaultPaletteTitle)"
        return Button {
            selectTheme(theme)
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                ZStack(alignment: .topTrailing) {
                    if isXmas {
                        Christmas3DSettingsPreview()
                    } else {
                        DefaultGlassMiniPreview()
                    }
                    if selected {
                        ZStack {
                            Circle().fill(accent).frame(width: 26, height: 26)
                            Circle().strokeBorder(.white, lineWidth: 2).frame(width: 26, height: 26)
                            Image(systemName: "checkmark").font(.system(size: 12, weight: .heavy)).foregroundStyle(.white)
                        }
                        .shadow(color: accent.opacity(0.45), radius: 4, y: 2)
                        .padding(6)
                    } else {
                        Circle()
                            .strokeBorder(.white.opacity(0.9), lineWidth: 1.6)
                            .frame(width: 24, height: 24)
                            .background(Circle().fill(Color.black.opacity(0.16)))
                            .padding(7)
                    }
                }
                .frame(height: 104)
                .frame(maxWidth: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(selected ? accent : Color.white.opacity(0.5), lineWidth: selected ? 3 : 1)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(name)
                        .font(.system(size: 16, weight: .heavy, design: .rounded))
                        .foregroundStyle(ClayInk.text)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.system(size: 10.5, weight: .bold, design: .rounded))
                        .foregroundStyle(ClayInk.textSecondary)
                        .lineLimit(1).minimumScaleFactor(0.72)
                }
                .padding(.horizontal, 2)
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(selected ? accent.opacity(0.10) : ClayInk.ice.opacity(0.65))
            }
            .overlay {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(selected ? accent : ClayInk.iceWall.opacity(0.9), lineWidth: selected ? 2.5 : 1)
            }
            .scaleEffect(selected ? 1.0 : 0.975)
            .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .buttonStyle(ClayPressStyle(scale: 0.96))
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("settings_theme_\(theme.rawValue)")
        .accessibilityLabel(isXmas ? "圣诞节主题，可爱 3D 画风，雪夜玩具世界" : "默认主题，液态玻璃风格，\(subtitle)")
        .accessibilityValue(selected ? "已选中" : "未选中")
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .animation(themeAnimation, value: selected)
    }

    private var defaultPaletteTitle: String {
        let p = model.settings.palette == .christmas ? model.settings.lastStandardPalette : model.settings.palette
        switch p {
        case .ocean: return "深海蓝"
        case .paper: return "纸墨"
        case .midnight: return "午夜紫"
        case .nord: return "极地"
        case .rose: return "玫瑰松"
        case .mocha: return "摩卡"
        case .gruvbox: return "复古暖"
        case .christmas: return "深海蓝"
        }
    }

    private func selectTheme(_ newTheme: AppTheme) {
        guard model.settings.theme != newTheme else { return }
        withAnimation(themeAnimation) { model.settings.selectTheme(newTheme) }
        Haptics.shared.select(settings: model.settings)
    }

    // MARK: 数据

    private var dataSection: some View {
        sectionCard("数据", systemImage: "externaldrive.fill", pastel: ClayInk.skyPastel, pastelDeep: Color(hex: 0x2E7BD6)) {
            infoRow("题库", "\(model.bank.puzzles.count) 题", systemImage: "books.vertical.fill")
            rowDivider
            infoRow("每日完成", "\(model.dailyRecords.values.filter { $0.status == .completed }.count) 天", systemImage: "calendar.badge.checkmark")
            rowDivider
            infoRow("同步", "仅本地（预留 CloudKit）", systemImage: "icloud.slash.fill")
            if let s = model.session {
                rowDivider
                infoRow("当前对局", s.mode == .daily ? "每日 \(s.dailyDate ?? "")" : s.puzzle.difficulty.displayName, systemImage: "gamecontroller.fill")
            }
            rowDivider
            Button {
                showResetConfirm = true
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "trash.fill").font(.subheadline.weight(.heavy))
                    Text("重置全部数据").font(.system(.subheadline, design: .rounded).weight(.heavy))
                }
                .foregroundStyle(ClayInk.red)
                .frame(maxWidth: .infinity)
                .frame(height: 42)
                .background {
                    RoundedRectangle(cornerRadius: 16, style: .continuous).fill(ClayInk.strawberry.opacity(0.55))
                }
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.white.opacity(0.7), lineWidth: 1))
            }
            .buttonStyle(ClayPressStyle(scale: 0.97))
            .accessibilityIdentifier("settings_reset")
        }
    }

    private func infoRow(_ title: String, _ value: String, systemImage: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: systemImage).font(.caption.weight(.bold)).foregroundStyle(ClayInk.red).frame(width: 18)
            Text(title).font(.system(.subheadline, design: .rounded).weight(.semibold)).foregroundStyle(ClayInk.text)
            Spacer(minLength: 8)
            Text(value)
                .font(.system(.subheadline, design: .rounded).weight(.heavy))
                .foregroundStyle(ClayInk.textSecondary)
                .multilineTextAlignment(.trailing)
        }
    }

    // MARK: 关于

    private var aboutSection: some View {
        sectionCard("关于", systemImage: "heart.fill", pastel: ClayInk.strawberry, pastelDeep: ClayInk.strawberryDeep) {
            infoRow("版本", "1.0.0", systemImage: "tag.fill")
            rowDivider
            infoRow("面向系统", "iOS 27.2 · macOS 27.2", systemImage: "iphone.gen3")
            rowDivider
            footnoteText("广告位已在界面底部预留（AdProvider 协议），当前版本未接入任何广告 SDK。")
        }
    }

    private func resetAll() {
        let store = model.repository.store
        let keys = [StoreKeys.settings, StoreKeys.save, StoreKeys.stats, StoreKeys.dailyRecords,
                    StoreKeys.recentPuzzleIds, StoreKeys.seenVariantKeys, StoreKeys.syncUpdatedAt]
        keys.forEach { store.removeObject(forKey: $0) }
        model.flashToast("已重置，正在重新载入…")
        model.resetRuntimeState()
    }
}

/// 「默认」主题的浅蓝液态玻璃缩影（与 SettingsView 的 DefaultGlassPreview 同风格，自包含在此文件）。
struct DefaultGlassMiniPreview: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: 0xEAF2FC), Color(hex: 0xD5E2F4)], startPoint: .topLeading, endPoint: .bottomTrailing)
            RadialGradient(colors: [Color(hex: 0x1565C0).opacity(0.30), .clear], center: .topLeading, startRadius: 0, endRadius: 110)
            RadialGradient(colors: [Color(hex: 0xC77700).opacity(0.16), .clear], center: .bottomTrailing, startRadius: 0, endRadius: 110)
            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 5).fill(.white.opacity(0.75)).frame(width: 44, height: 16)
                    Spacer()
                    Circle().fill(Color(hex: 0x1565C0).opacity(0.9)).frame(width: 16, height: 16)
                }
                RoundedRectangle(cornerRadius: 8).fill(.white.opacity(0.68)).frame(height: 26)
                    .overlay(alignment: .leading) {
                        HStack(spacing: 4) {
                            ForEach(0..<4, id: \.self) { i in
                                RoundedRectangle(cornerRadius: 2)
                                    .fill(i == 0 ? Color(hex: 0x1565C0) : Color(hex: 0x9DB4CF).opacity(0.7))
                                    .frame(width: 14, height: 14)
                            }
                        }
                        .padding(.leading, 8)
                    }
                HStack(spacing: 5) {
                    RoundedRectangle(cornerRadius: 5).fill(Color(hex: 0x1565C0)).frame(width: 36, height: 18)
                    RoundedRectangle(cornerRadius: 5).fill(.white.opacity(0.7)).frame(width: 36, height: 18)
                    RoundedRectangle(cornerRadius: 5).fill(Color(hex: 0xC77700).opacity(0.8)).frame(width: 26, height: 18)
                }
            }
            .padding(10)
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}
