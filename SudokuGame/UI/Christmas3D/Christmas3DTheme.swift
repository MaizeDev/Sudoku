//
//  Christmas3DTheme.swift
//  SudokuGame / UI / Christmas3D
//
//  v2「捏出来的糖果圣诞」整套 UI：黏土/搪胶玩具质感（Clay Surface）、夜空背景、玩具字牌、粉彩按钮、
//  3D 棋盘（姜饼奶油底座 + 81 个凸起奶油方块）、数字键盘、完成结算、每日/日历/统计重设计。
//  仅在 `model.settings.theme == .christmas` 时由 RootTabView / ContentView 分支进入；默认主题完全走原视图。
//

import SwiftUI

// MARK: - 糖果黏土色板（Clay tokens；不进 Palette 的 21 字段）

public enum ClayInk {
    // 夜空
    static let nightTop = Color(hex: 0x2B3AA8)
    static let nightMid = Color(hex: 0x4F62D8)
    static let nightBottom = Color(hex: 0xBFE9FF)
    // 奶油
    static let creamLight = Color(hex: 0xFFFDF7)
    static let cream = Color(hex: 0xFFFBF2)
    static let creamDeep = Color(hex: 0xF4E9D2)
    static let creamWall = Color(hex: 0xE2D2B4)
    // 冰蓝
    static let iceLight = Color(hex: 0xF4F9FF)
    static let ice = Color(hex: 0xEAF2FF)
    static let iceDeep = Color(hex: 0xD6E6FA)
    static let iceWall = Color(hex: 0xB9CDEB)
    // 糖果红（主按钮 / 选中）
    static let redLight = Color(hex: 0xE8435F)
    static let red = Color(hex: 0xD6294A)
    static let redDeep = Color(hex: 0xB21E3D)
    static let redWall = Color(hex: 0xA81C3E)
    static let redWallDeep = Color(hex: 0x7E1230)
    // 天空按钮
    static let skyLight = Color(hex: 0xD6ECFF)
    static let sky = Color(hex: 0xB9DFFF)
    static let skyDeep = Color(hex: 0x8EC8F5)
    static let skyWall = Color(hex: 0x2B3A8F)
    // 粉彩（粉彩底上只用海军蓝字）
    static let mint = Color(hex: 0xA9F0CF)
    static let mintDeep = Color(hex: 0x3FBF7E)
    static let skyPastel = Color(hex: 0xBDE4FF)
    static let apricot = Color(hex: 0xFFE0A8)
    static let apricotDeep = Color(hex: 0xD88A1C)
    static let lilac = Color(hex: 0xE3D1FF)
    static let lilacDeep = Color(hex: 0x8E6BD8)
    static let strawberry = Color(hex: 0xFFC9D2)
    static let strawberryDeep = Color(hex: 0xD6294A)
    // 海军蓝文字 / 阴影
    static let navy = Color(hex: 0x27325E)
    static let navyDeep = Color(hex: 0x1A2347)
    static let shadow = Color(hex: 0x1B2A6B)
    // 棋盘
    static let boardTop = Color(hex: 0xFFF4E2)
    static let boardMid = Color(hex: 0xF6E4C4)
    static let boardDeep = Color(hex: 0xE7CFA4)
    static let boardWall = Color(hex: 0xB98E5E)
    static let boardGap = Color(hex: 0xD9BE90)
    static let tileTop = Color(hex: 0xFFFFFF)
    static let tileMid = Color(hex: 0xFFFBF2)
    static let tileDeep = Color(hex: 0xF3E6CF)
    static let tileWall = Color(hex: 0xD9BE90)
    static let peerTop = Color(hex: 0xFFF6E4)
    static let peerMid = Color(hex: 0xFFF1D6)
    static let peerDeep = Color(hex: 0xF6DFB4)
    static let sameTop = Color(hex: 0xFFF5DC)
    static let sameMid = Color(hex: 0xFFEBC4)
    static let sameDeep = Color(hex: 0xF7D79A)
    static let wrongTop = Color(hex: 0xFFF0F3)
    static let wrongMid = Color(hex: 0xFFE0E6)
    static let wrongDeep = Color(hex: 0xF9C9D4)
    // 字色（与 Palette .christmas 一致）
    static let text = Color(hex: 0x27325E)
    static let textSecondary = Color(hex: 0x586691)
    static let given = Color(hex: 0x27325E)
    static let user = Color(hex: 0x1262BF)
    static let wrong = Color(hex: 0xC91F40)
    static let accent = Color(hex: 0xD6294A)
    static let hint = Color(hex: 0x955800)
    static let mintInk = Color(hex: 0x1F8F5F)
    static let goldInk = Color(hex: 0x9A5B00)
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: 1)
    }
}

extension Difficulty {
    /// 五档粉彩：入门薄荷 / 进阶天空 / 困难杏橙 / 专家丁香 / 极限草莓。
    var clayPastel: Color {
        switch self {
        case .easy: return ClayInk.mint
        case .medium: return ClayInk.skyPastel
        case .hard: return ClayInk.apricot
        case .expert: return ClayInk.lilac
        case .extreme: return ClayInk.strawberry
        }
    }
    var clayPastelDeep: Color {
        switch self {
        case .easy: return ClayInk.mintDeep
        case .medium: return Color(hex: 0x2E7BD6)
        case .hard: return ClayInk.apricotDeep
        case .expert: return ClayInk.lilacDeep
        case .extreme: return ClayInk.strawberryDeep
        }
    }
}

// MARK: - Clay Surface 修饰器

public struct ClaySurfaceModifier: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var radius: CGFloat = 26
    var tint: Color? = nil
    var interactive: Bool = false
    var prominent: Bool = false

    private let diagonal = UnitPoint(x: 0.12, y: 0.0)

    public func body(content: Content) -> some View {
        let wall: CGFloat = prominent ? (radius >= 30 ? 8 : 5) : (radius >= 30 ? 8 : 6)
        let shadowRadius: CGFloat = radius >= 30 ? 18 : 14
        let shadowY: CGFloat = radius >= 30 ? 14 : 10
        content
            .background {
                // 背景装饰全部不拦截触摸、对无障碍隐藏（内容本身必须保持可点可读）。
                ZStack {
                    // 底部厚度侧壁（solid offset）
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .fill(wallColor)
                        .offset(y: wall)
                    // 顶面：左上受光 → 右下渐暗
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .fill(
                            LinearGradient(
                                stops: [
                                    .init(color: topColor, location: 0),
                                    .init(color: midColor, location: 0.55),
                                    .init(color: deepColor, location: 1)
                                ],
                                startPoint: .topLeading, endPoint: .bottomTrailing
                            )
                        )
                    // 顶部 1.5pt 高光描边（只在上半，向下淡出）
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .strokeBorder(
                            LinearGradient(colors: [Color.white.opacity(0.8), Color.white.opacity(0.05)],
                                           startPoint: .top, endPoint: .bottom),
                            lineWidth: 1.5
                        )
                        .opacity(prominent ? 0.5 : 1)
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
            .shadow(color: ClayInk.shadow.opacity(prominent ? 0.30 : 0.22), radius: shadowRadius, x: 0, y: shadowY)
    }

    // 颜色解析
    private var resolvedTint: Color? {
        if let tint { return tint }
        return nil
    }
    private var isIce: Bool { resolvedTint == ClayInk.ice }
    private var isRed: Bool { resolvedTint == ClayInk.red || prominent }
    private var isApricot: Bool { resolvedTint == ClayInk.apricot }
    private var isStrawberry: Bool { resolvedTint == ClayInk.strawberry }
    private var isMint: Bool { resolvedTint == ClayInk.mint }

    private var topColor: Color {
        if isRed { return ClayInk.redLight }
        if isApricot { return Color(hex: 0xFFF1D2) }
        if isStrawberry { return Color(hex: 0xFFE4E9) }
        if isMint { return Color(hex: 0xD9FBEC) }
        if isIce { return ClayInk.iceLight }
        return ClayInk.creamLight
    }
    private var midColor: Color {
        if isRed { return ClayInk.red }
        if isApricot { return ClayInk.apricot }
        if isStrawberry { return ClayInk.strawberry }
        if isMint { return ClayInk.mint }
        if isIce { return ClayInk.ice }
        return ClayInk.cream
    }
    private var deepColor: Color {
        if isRed { return ClayInk.redDeep }
        if isApricot { return Color(hex: 0xFFD58A) }
        if isStrawberry { return Color(hex: 0xFFB3C1) }
        if isMint { return Color(hex: 0x8FE6C0) }
        if isIce { return ClayInk.iceDeep }
        return ClayInk.creamDeep
    }
    private var wallColor: Color {
        if isRed { return ClayInk.redWall }
        if isApricot { return Color(hex: 0xD99B4A) }
        if isStrawberry { return Color(hex: 0xD98A98) }
        if isMint { return Color(hex: 0x4FB58C) }
        if isIce { return ClayInk.iceWall }
        return ClayInk.creamWall
    }
}

public extension View {
    /// 黏土/搪胶卡片：奶油默认；`tint` 可选 `.red/.ice/.apricot/.mint/.strawberry` 等；`prominent` 为糖果红主按钮。
    func claySurface(radius: CGFloat = 26, tint: Color? = nil, prominent: Bool = false, interactive: Bool = false) -> some View {
        modifier(ClaySurfaceModifier(radius: radius, tint: tint, interactive: interactive, prominent: prominent))
    }
}

/// 按压缩放按钮样式：按下 0.955 / 松开 spring 0.3 bounce 0.45（Reduce Motion 无动画）。
struct ClayPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var scale: CGFloat = 0.955
    var enabled: Bool = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && enabled ? scale : 1)
            .offset(y: configuration.isPressed && enabled ? 1.5 : 0)
            .animation(reduceMotion ? nil : (configuration.isPressed ? .easeOut(duration: 0.12) : .spring(duration: 0.3, bounce: 0.45)),
                       value: configuration.isPressed)
    }
}

/// 圆形小装饰（星星 / 雪花 / 铃铛），纯 SwiftUI 矢量。
struct ClayStarGlyph: View {
    var color: Color = Color(hex: 0xFFC83D)
    var body: some View {
        Image(systemName: "star.fill")
            .foregroundStyle(
                LinearGradient(colors: [Color(hex: 0xFFE38A), color], startPoint: .top, endPoint: .bottom)
            )
            .shadow(color: Color(hex: 0xD88A1C).opacity(0.35), radius: 1, y: 1)
    }
}

struct ClayBellGlyph: View {
    var color: Color = Color(hex: 0xD88A1C)
    var body: some View {
        Image(systemName: "bell.fill")
            .foregroundStyle(color)
            .shadow(color: Color(hex: 0xD88A1C).opacity(0.3), radius: 1, y: 1)
    }
}

// MARK: - 夜空背景（静态渐变 + 星点 + 柔光；可选轻量飘雪 Canvas）

/// 夜空渐变背景：`showsStars` 顶部静态星点与柔光；`showsSnow` 少量 Canvas 飘雪（受 animates 门控）。
public struct ChristmasSkyBackground: View {
    private let showsSnow: Bool
    private let animates: Bool
    public init(showsSnow: Bool = false, animates: Bool = false) {
        self.showsSnow = showsSnow
        self.animates = animates
    }

    public var body: some View {
        ZStack {
            LinearGradient(
                stops: [
                    .init(color: ClayInk.nightTop, location: 0.0),
                    .init(color: ClayInk.nightMid, location: 0.34),
                    .init(color: ClayInk.nightBottom, location: 0.88),
                    .init(color: Color(hex: 0xE9F6FF), location: 1.0)
                ],
                startPoint: .top, endPoint: .bottom
            )
            // 柔光
            RadialGradient(colors: [Color(hex: 0x8FD8FF).opacity(0.25), .clear], center: UnitPoint(x: 0.12, y: 0.08), startRadius: 2, endRadius: 220)
            RadialGradient(colors: [Color(hex: 0xFFE08A).opacity(0.18), .clear], center: UnitPoint(x: 0.92, y: 0.42), startRadius: 2, endRadius: 200)
            // 顶部星点（静态、确定性分布，无随机源）。
            Canvas { context, size in
                let stars: [(CGFloat, CGFloat, CGFloat, Double)] = [
                    (0.06, 0.035, 1.6, 0.85), (0.14, 0.075, 1.2, 0.6), (0.22, 0.03, 1.4, 0.75),
                    (0.31, 0.065, 1.0, 0.5), (0.40, 0.028, 1.7, 0.9), (0.48, 0.08, 1.1, 0.55),
                    (0.57, 0.04, 1.5, 0.8), (0.65, 0.072, 1.0, 0.5), (0.73, 0.03, 1.6, 0.85),
                    (0.81, 0.066, 1.2, 0.6), (0.88, 0.032, 1.5, 0.8), (0.94, 0.078, 1.0, 0.5),
                    (0.10, 0.115, 1.0, 0.4), (0.53, 0.115, 1.0, 0.42), (0.86, 0.118, 1.1, 0.45)
                ]
                for s in stars {
                    let rect = CGRect(x: s.0 * size.width, y: s.1 * size.height, width: s.2, height: s.2)
                    context.fill(Path(ellipseIn: rect), with: .color(.white.opacity(s.3)))
                }
            }
            .frame(height: 170)
            .frame(maxHeight: .infinity, alignment: .top)
            .allowsHitTesting(false)
            if showsSnow {
                ClaySnowCanvas(animates: animates)
                    .allowsHitTesting(false)
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

/// 轻量 Canvas 飘雪（仅装饰，粒子固定 24 颗，无 Timer）。
struct ClaySnowCanvas: View {
    let animates: Bool
    @State private var start = Date()
    private static let flakes: [(CGFloat, CGFloat, CGFloat, Double)] = (0..<22).map { i in
        let x = CGFloat((i * 37 + 11) % 100) / 100
        let y = CGFloat((i * 53 + 7) % 100) / 100
        let r = CGFloat(1.2 + CGFloat(i % 4) * 0.7)
        let speed = 0.6 + Double(i % 5) * 0.12
        return (x, y, r, speed)
    }

    var body: some View {
        if animates {
            TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
                let t = timeline.date.timeIntervalSinceReferenceDate
                Canvas { context, size in
                    for f in Self.flakes {
                        let yy = (f.1 + CGFloat(t * f.3 * 0.045).truncatingRemainder(dividingBy: 1)) 
                        let y = (yy.truncatingRemainder(dividingBy: 1)) * size.height
                        let x = f.0 * size.width + sin(t * 0.7 + Double(f.0) * 9) * 10
                        let rect = CGRect(x: x, y: y, width: f.2 * 2, height: f.2 * 2)
                        context.fill(Path(ellipseIn: rect), with: .color(.white.opacity(0.55)))
                    }
                }
            }
        } else {
            Canvas { context, size in
                for f in Self.flakes {
                    let rect = CGRect(x: f.0 * size.width, y: f.1 * size.height, width: f.2 * 2, height: f.2 * 2)
                    context.fill(Path(ellipseIn: rect), with: .color(.white.opacity(0.45)))
                }
            }
        }
    }
}

// MARK: - 玩具字牌「数独」

/// 玩具字牌：白字 40 heavy rounded + 海军蓝 2pt 厚描边 + 下偏 3pt 实色侧壁 + 顶部高光。
public struct ToyTitle: View {
    let text: String
    var size: CGFloat = 40
    public init(_ text: String = "数独", size: CGFloat = 40) {
        self.text = text
        self.size = size
    }

    public var body: some View {
        let font = Font.system(size: size, weight: .heavy, design: .rounded)
        ZStack {
            // 侧壁（向下 3pt 深色层 + 4 向描边）
            ForEach(Array(stride(from: 3.0, through: 1.0, by: -1.0).map { CGFloat($0) }), id: \.self) { d in
                Text(text).font(font)
                    .foregroundStyle(ClayInk.navyDeep)
                    .offset(y: d * 2)
            }
            ForEach(0..<8, id: \.self) { i in
                let a = CGFloat(i) * .pi / 4
                Text(text).font(font)
                    .foregroundStyle(ClayInk.navy)
                    .offset(x: cos(a) * 1.6, y: sin(a) * 1.6)
            }
            Text(text).font(font)
                .foregroundStyle(
                    LinearGradient(colors: [Color.white, Color(hex: 0xFFF4F7)], startPoint: .top, endPoint: .bottom)
                )
                .overlay(alignment: .top) {
                    // 顶部高光：细窄白亮层（文字内部）
                    Text(text).font(font)
                        .foregroundStyle(Color.white)
                        .mask(
                            LinearGradient(colors: [.white, .clear], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.55))
                        )
                        .offset(y: -0.5)
                }
                .shadow(color: ClayInk.navyDeep.opacity(0.35), radius: 0, x: 0, y: 1.5)
        }
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
    }
}

// MARK: - 公共小控件

/// 粉彩圆钮（难度图标 / 每日铃铛）：顶面粉彩渐变 + 下缘深色侧壁 + 高光。
struct ClayPastelBadge: View {
    let systemName: String
    let fill: Color
    let deep: Color
    var size: CGFloat = 38
    var iconColor: Color = ClayInk.text

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.32, style: .continuous)
                .fill(deep.opacity(0.85))
                .offset(y: 2.5)
            RoundedRectangle(cornerRadius: size * 0.32, style: .continuous)
                .fill(LinearGradient(colors: [fill.opacity(1.0), deep.opacity(0.62)], startPoint: .topLeading, endPoint: .bottomTrailing))
            RoundedRectangle(cornerRadius: size * 0.32, style: .continuous)
                .strokeBorder(LinearGradient(colors: [.white.opacity(0.85), .white.opacity(0.05)], startPoint: .top, endPoint: .bottom), lineWidth: 1.2)
            Image(systemName: systemName)
                .font(.system(size: size * 0.44, weight: .bold))
                .foregroundStyle(iconColor)
                .shadow(color: .white.opacity(0.5), radius: 0, y: -0.5)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// 粉彩小标签（胶囊）。
struct ClayTag: View {
    let text: String
    var fill: Color = ClayInk.apricot
    var ink: Color = ClayInk.text
    var body: some View {
        Text(text)
            .font(.caption2.weight(.heavy))
            .foregroundStyle(ink)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(Capsule().fill(fill))
            .overlay(Capsule().strokeBorder(.white.opacity(0.55), lineWidth: 0.8))
    }
}

/// 冰蓝 44pt 圆形 Clay 钮（返回 / 暂停 / 月切换）。
struct ClayCircleButton: View {
    let systemName: String
    let id: String
    var label: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle().fill(ClayInk.skyWall).offset(y: 4)
                Circle().fill(
                    LinearGradient(colors: [ClayInk.skyLight, ClayInk.sky, ClayInk.skyDeep],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                )
                Circle().strokeBorder(
                    LinearGradient(colors: [.white.opacity(0.9), .white.opacity(0.05)], startPoint: .top, endPoint: .bottom),
                    lineWidth: 1.5
                )
                Image(systemName: systemName)
                    .font(.system(size: 17, weight: .heavy))
                    .foregroundStyle(ClayInk.text)
            }
            .frame(width: 44, height: 44)
            .contentShape(Circle())
            .shadow(color: ClayInk.shadow.opacity(0.24), radius: 8, y: 5)
        }
        .buttonStyle(ClayPressStyle(scale: 0.90))
        .accessibilityIdentifier(id)
        .accessibilityLabel(label)
    }
}

/// 糖果红主按钮 / 奶油次按钮（文字自动选择高对比色）。
struct ClayActionButton: View {
    let title: String
    var systemImage: String? = nil
    var prominent: Bool = true
    var tint: Color? = nil
    var height: CGFloat = 52
    var id: String? = nil
    var action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var foreground: Color {
        if let tint {
            if tint == ClayInk.strawberry { return ClayInk.text }
            if tint == ClayInk.mint || tint == ClayInk.apricot || tint == ClayInk.lilac || tint == ClayInk.skyPastel { return ClayInk.text }
        }
        return prominent ? .white : ClayInk.text
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let systemImage {
                    Image(systemName: systemImage).font(.headline.weight(.heavy))
                }
                Text(title).font(.system(.headline, design: .rounded).weight(.heavy))
            }
            .foregroundStyle(foreground)
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .claySurface(radius: 22, tint: prominent ? nil : tint, prominent: prominent)
        }
        .buttonStyle(ClayPressStyle())
        .accessibilityIdentifier(id ?? "")
        .accessibilityLabel(title)
    }
}

/// 糖果粉彩胶囊（每日状态 / 连胜）。
struct ClayCapsuleLabel: View {
    let text: String
    var systemImage: String? = nil
    var fill: Color = ClayInk.mint
    var ink: Color = ClayInk.text
    var body: some View {
        HStack(spacing: 5) {
            if let systemImage { Image(systemName: systemImage).font(.caption.weight(.bold)) }
            Text(text).font(.caption.weight(.heavy))
        }
        .foregroundStyle(ink)
        .padding(.horizontal, 11).padding(.vertical, 6)
        .background {
            ZStack {
                Capsule().fill(ink.opacity(0.18)).offset(y: 2)
                Capsule().fill(LinearGradient(colors: [fill.opacity(1), fill.opacity(0.82)], startPoint: .top, endPoint: .bottom))
                Capsule().strokeBorder(LinearGradient(colors: [.white.opacity(0.85), .white.opacity(0.05)], startPoint: .top, endPoint: .bottom), lineWidth: 1)
            }
        }
        .fixedSize()
    }
}

// MARK: - 首页 ChristmasHomeView

public struct ChristmasHomeView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    /// 3D 场景高度（iPhone Air 900pt 一屏规则见 §6.1：默认 160，特矮窗口降 140）。
    @State private var appeared = false

    public init() {}

    private var animatesScene: Bool { model.animationsActive && !reduceMotion && scenePhase == .active }
    private var lowPower: Bool { ProcessInfo.processInfo.isLowPowerModeEnabled }

    public var body: some View {
        GeometryReader { geo in
            let short = geo.size.height < 720
            let heroHeight: CGFloat = short ? 128 : 160
            ZStack(alignment: .top) {
                ChristmasSkyBackground(showsSnow: false, animates: false)
                ScrollView(showsIndicators: false) {
                    VStack(spacing: short ? 8 : 10) {
                        header
                        hero(height: heroHeight)
                        entryCards
                        startSection
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 6)
                    .padding(.bottom, 108)
                    .frame(maxWidth: 560)
                    .frame(maxWidth: .infinity)
                    .opacity(appeared ? 1 : 0.001)
                    .scaleEffect(appeared ? 1 : 0.98)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onAppear {
            if reduceMotion {
                appeared = true
            } else {
                withAnimation(.spring(duration: 0.45, bounce: 0.28)) { appeared = true }
            }
        }
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    // MARK: header

    private var header: some View {
        HStack(alignment: .center, spacing: 10) {
            ZStack {
                if let m = model.session, !m.isCompleted {
                    // 只有存在进行中的对局时显示提醒小铃
                    ClayPastelBadge(systemName: "gamecontroller.fill", fill: ClayInk.skyPastel, deep: Color(hex: 0x2E7BD6), size: 34, iconColor: ClayInk.text)
                } else {
                    ClayPastelBadge(systemName: "gift.fill", fill: ClayInk.strawberry, deep: ClayInk.strawberryDeep, size: 34, iconColor: ClayInk.redWallDeep)
                }
            }
            ToyTitle("数独", size: 38)
                .accessibilityIdentifier("home_title")
            Spacer(minLength: 4)
            HStack(spacing: 6) {
                ClayCapsuleLabel(text: "连胜 \(model.currentStreak) 天", systemImage: "flame.fill", fill: ClayInk.apricot, ink: ClayInk.text)
            }
        }
        .padding(.top, 2)
    }

    // MARK: 3D hero

    private func hero(height: CGFloat) -> some View {
        ZStack {
            ChristmasHeroScene(animates: animatesScene, lowPower: lowPower, scale: 1)
                .frame(maxWidth: .infinity)
                .frame(height: height)
            // 底部羽化到浅天蓝：雪地下沿自然融进夜空/下方卡片区，无矩形接缝。
            LinearGradient(
                stops: [
                    .init(color: ClayInk.nightMid.opacity(0.0), location: 0.0),
                    .init(color: Color(hex: 0x6E8BE8).opacity(0.0), location: 0.55),
                    .init(color: Color(hex: 0x9CC4F7).opacity(0.55), location: 0.80),
                    .init(color: Color(hex: 0xC9E6FF).opacity(0.96), location: 1.0)
                ],
                startPoint: .top, endPoint: .bottom
            )
            .frame(height: height)
            // 水平方向也羽化，避免浅蓝矩形两侧出现硬边。
            .mask {
                LinearGradient(stops: [
                    .init(color: .white.opacity(0.0), location: 0.0),
                    .init(color: .white, location: 0.10),
                    .init(color: .white, location: 0.90),
                    .init(color: .white.opacity(0.0), location: 1.0)
                ], startPoint: .leading, endPoint: .trailing)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    // MARK: 继续 / 每日

    @ViewBuilder
    private var entryCards: some View {
        if let s = model.session, !s.isCompleted {
            Button { model.continueGame() } label: {
                HStack(spacing: 12) {
                    ZStack {
                        Circle().fill(.white.opacity(0.22))
                        Image(systemName: "play.fill")
                            .font(.system(size: 17, weight: .heavy))
                            .foregroundStyle(.white)
                            .offset(x: 1.5)
                    }
                    .frame(width: 40, height: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("继续游戏")
                            .font(.system(size: 19, weight: .heavy, design: .rounded))
                            .foregroundStyle(.white)
                        Text(continueSubtitle(s))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.78)
                    }
                    Spacer(minLength: 4)
                    ZStack {
                        Circle().fill(.white.opacity(0.26))
                        Image(systemName: "chevron.right").font(.footnote.weight(.heavy)).foregroundStyle(.white)
                    }
                    .frame(width: 30, height: 30)
                }
                .padding(.horizontal, 14)
                .frame(height: 72)
                .contentShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                .claySurface(radius: 26, prominent: true)
            }
            .buttonStyle(ClayPressStyle())
            .accessibilityIdentifier("home_continue")
        }
        Button { model.openDaily() } label: {
            HStack(spacing: 12) {
                ClayPastelBadge(systemName: "bell.fill", fill: ClayInk.apricot, deep: ClayInk.apricotDeep, size: 42, iconColor: Color(hex: 0x9A5B00))
                VStack(alignment: .leading, spacing: 2) {
                    Text("每日挑战")
                        .font(.system(size: 17, weight: .heavy, design: .rounded))
                        .foregroundStyle(ClayInk.text)
                    Text("主力难度：\(model.mainDifficulty.displayName)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ClayInk.textSecondary)
                        .lineLimit(1).minimumScaleFactor(0.8)
                }
                Spacer(minLength: 4)
                Text(dailyStatusText)
                    .font(.caption2.weight(.heavy))
                    .foregroundStyle(ClayInk.text)
                    .padding(.horizontal, 9).padding(.vertical, 4)
                    .background(Capsule().fill(ClayInk.ice))
                    .overlay(Capsule().strokeBorder(.white.opacity(0.8), lineWidth: 1))
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.heavy))
                    .foregroundStyle(ClayInk.textSecondary)
            }
            .padding(.horizontal, 14)
            .frame(height: 68)
            .contentShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            .claySurface(radius: 26)
        }
        .buttonStyle(ClayPressStyle())
        .accessibilityIdentifier("home_daily")
    }

    private var dailyStatusText: String {
        switch model.dailyStatus(for: model.todayKey) {
        case .completed: return "已完成"
        case .inProgress: return "进行中"
        case .notStarted: return "未开始"
        }
    }

    private func continueSubtitle(_ s: GameSession) -> String {
        let givens = s.initialBoard.values.filter { $0 != 0 }.count
        let filled = s.board.values.filter { $0 != 0 }.count - givens
        let mode = s.mode == .daily ? "每日 · \(s.dailyDate ?? "")" : s.puzzle.difficulty.displayName
        return "\(mode) · 已填 \(filled) 格 · \(TimeText.format(s.elapsedSeconds))"
    }

    // MARK: 开始新局 + 五档难度

    private var startSection: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Text("开始新局")
                    .font(.system(size: 19, weight: .heavy, design: .rounded))
                    .foregroundStyle(ClayInk.navy)
                Spacer()
                if model.isGeneratingPuzzle {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small).tint(ClayInk.navy)
                        Text("生成题目中…").font(.caption.weight(.semibold)).foregroundStyle(ClayInk.text)
                    }
                    .accessibilityIdentifier("home_generating")
                } else if let sug = model.suggestedDifficulty {
                    Text("试试「\(sug.displayName)」")
                        .font(.caption.weight(.heavy)).foregroundStyle(ClayInk.goldInk)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Capsule().fill(ClayInk.apricot))
                }
            }
            .padding(.horizontal, 2)
            .padding(.top, 2)
            VStack(spacing: 8) {
                ForEach(Difficulty.allCases, id: \.self) { d in
                    difficultyRow(d)
                }
            }
        }
    }

    private func difficultyRow(_ d: Difficulty) -> some View {
        Button {
            SessionStarter.start(difficulty: d, model: model)
        } label: {
            HStack(spacing: 12) {
                ClayPastelBadge(systemName: d.symbolName, fill: d.clayPastel, deep: d.clayPastelDeep, size: 38, iconColor: ClayInk.text)
                VStack(alignment: .leading, spacing: 1) {
                    Text(d.displayName)
                        .font(.system(size: 17, weight: .heavy, design: .rounded))
                        .foregroundStyle(ClayInk.text)
                    Text(d.subtitle)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(ClayInk.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.78)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.heavy))
                    .foregroundStyle(ClayInk.textSecondary.opacity(0.7))
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity)
            .frame(height: 54)
            .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .claySurface(radius: 22)
        }
        .buttonStyle(ClayPressStyle(scale: 0.97))
        .accessibilityIdentifier("start_\(d.rawValue)")
    }
}

// MARK: - 自定义 Clay 标签栏（首页 / 日历 / 统计 / 设置）

/// 奶油托盘 + 选中糖果红圆钮（上浮 + 白图标）+ 未选图标/文字。
struct ClayTabBar: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum Item: String, CaseIterable {
        case home, calendar, stats, settings
        var title: String {
            switch self {
            case .home: return "首页"
            case .calendar: return "日历"
            case .stats: return "统计"
            case .settings: return "设置"
            }
        }
        var symbol: String {
            switch self {
            case .home: return "house.fill"
            case .calendar: return "calendar"
            case .stats: return "chart.bar.fill"
            case .settings: return "gearshape.fill"
            }
        }
        var id: String { "tab_\(rawValue)" }
        var route: AppRoute {
            switch self {
            case .home: return .home
            case .calendar: return .calendar
            case .stats: return .stats
            case .settings: return .settings
            }
        }
    }

    private var current: Item {
        switch model.route {
        case .home, .daily, .game: return .home
        case .calendar: return .calendar
        case .stats: return .stats
        case .settings: return .settings
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Item.allCases, id: \.self) { item in
                let active = current == item
                Button {
                    if model.route != item.route { model.route = item.route }
                } label: {
                    VStack(spacing: active ? 1 : 3) {
                        ZStack {
                            if active {
                                Circle()
                                    .fill(ClayInk.redWall)
                                    .frame(width: 46, height: 46)
                                    .offset(y: 4)
                                Circle()
                                    .fill(LinearGradient(colors: [Color(hex: 0xFF6A82), ClayInk.red, ClayInk.redDeep],
                                                          startPoint: .topLeading, endPoint: .bottomTrailing))
                                    .frame(width: 46, height: 46)
                                Circle()
                                    .strokeBorder(LinearGradient(colors: [.white.opacity(0.9), .white.opacity(0.05)],
                                                                 startPoint: .top, endPoint: .bottom), lineWidth: 1.5)
                                    .frame(width: 46, height: 46)
                                Image(systemName: item.symbol)
                                    .font(.system(size: 18, weight: .heavy))
                                    .foregroundStyle(.white)
                            } else {
                                Image(systemName: item.symbol)
                                    .font(.system(size: 19, weight: .semibold))
                                    .foregroundStyle(ClayInk.textSecondary)
                                    .frame(height: 46)
                            }
                        }
                        .frame(height: 46)
                        .offset(y: active ? -7 : 0)
                        Text(item.title)
                            .font(.system(size: 11, weight: active ? .heavy : .semibold, design: .rounded))
                            .foregroundStyle(active ? ClayInk.accent : ClayInk.textSecondary)
                        if active {
                            Circle().fill(Color(hex: 0xFFC83D)).frame(width: 4, height: 4).offset(y: -2)
                        } else {
                            Color.clear.frame(width: 4, height: 4)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 64)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier(item.id)
                .accessibilityLabel(item.title)
                .accessibilityAddTraits(active ? [.isButton, .isSelected] : .isButton)
                .animation(reduceMotion ? nil : .spring(duration: 0.26, bounce: 0.5), value: active)
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 66)
        .background {
            ZStack {
                RoundedRectangle(cornerRadius: 30, style: .continuous)
                    .fill(ClayInk.creamWall)
                    .offset(y: 5)
                RoundedRectangle(cornerRadius: 30, style: .continuous)
                    .fill(LinearGradient(colors: [ClayInk.creamLight, ClayInk.cream, ClayInk.creamDeep],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                RoundedRectangle(cornerRadius: 30, style: .continuous)
                    .strokeBorder(LinearGradient(colors: [.white.opacity(0.9), .white.opacity(0.05)],
                                                 startPoint: .top, endPoint: .bottom), lineWidth: 1.5)
            }
            .shadow(color: ClayInk.shadow.opacity(0.26), radius: 14, y: 9)
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 4)
    }
}

/// 圣诞主题根容器：首页 / 每日 / 日历 / 统计 / 设置 / 对局页全分支。
public struct Christmas3DRootView: View {
    @EnvironmentObject private var model: AppModel

    public init() {}

    public var body: some View {
        ZStack(alignment: .bottom) {
            ChristmasSkyBackground(showsSnow: false, animates: false)
            Group {
                switch model.route {
                case .home: ChristmasHomeView()
                case .daily: ChristmasDailyView()
                case .calendar: ChristmasCalendarView()
                case .stats: ChristmasStatsView()
                case .settings: ChristmasSettingsView()
                case .game: ChristmasGameView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            if model.route != .game {
                ClayTabBar()
            }
        }
    }
}

/// 设置页主题卡里可替换的 3D 缩略预览（供 dev-theme 的 ThemeChoiceCard 调用）。
public struct Christmas3DSettingsPreview: View {
    public init() {}
    public var body: some View {
        ZStack {
            LinearGradient(stops: [
                .init(color: ClayInk.nightTop, location: 0),
                .init(color: ClayInk.nightMid, location: 0.55),
                .init(color: ClayInk.nightBottom, location: 1)
            ], startPoint: .top, endPoint: .bottom)
            Christmas3DThumbnail(palette: .christmas, isSelected: false)
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}
