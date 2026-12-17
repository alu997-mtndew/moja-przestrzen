import SwiftUI
import UIKit

struct SpacePalette: Equatable {
    var settings = AppearanceSettings()

    struct Colors {
        let background: UInt32, surface: UInt32, ink: UInt32, muted: UInt32, border: UInt32, accent: UInt32
        let segments: [UInt32]
    }

    var preferredScheme: ColorScheme? {
        switch settings.mode {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        case .theme: return settings.theme == .soft || settings.theme == .custom ? nil : .dark
        }
    }
    var font: Font.Design {
        switch settings.font {
        case .serif: .serif
        case .rounded: .rounded
        case .modern: .default
        case .mono: .monospaced
        }
    }
    var motion: Double { settings.motion }
    var lights: Double { settings.lights }

    func colors(dark: Bool) -> Colors {
        let hues: [UInt32]
        let bg: UInt32
        let surface: UInt32
        let accent: UInt32
        switch settings.theme {
        case .soft:
            hues = [0xA5C8B3, 0x8BBE82, 0xA49BDC, 0x6484B9, 0x67B4AE, 0xD581A5, 0xDBB270, 0x8E9BA7]
            bg = dark ? 0x101A20 : 0xF7F4EF
            surface = dark ? 0x1C292F : 0xFFFEFA
            accent = dark ? 0xC4D9C1 : 0x406052
        case .dew:
            hues = [0xB2FA18, 0x9FE32F, 0xE2E64B, 0x48C6B3, 0x75CC47, 0xEA5965, 0xF8A640, 0x8FB493]
            bg = dark ? 0x10160C : 0xF2F6E8
            surface = dark ? 0x1C2817 : 0xFDFFF5
            accent = dark ? 0xB5F528 : 0x456900
        case .cherry:
            hues = [0xD16688, 0xD0839E, 0x9C739F, 0x766BBA, 0x9D8FAF, 0xEA527C, 0xD7A080, 0xB49DAD]
            bg = dark ? 0x170F18 : 0xF8EFF3
            surface = dark ? 0x281C2A : 0xFFF9FC
            accent = dark ? 0xF0ABC2 : 0x98304E
        case .midnight:
            hues = [0x739BEA, 0x53BBE0, 0x998BF4, 0x657AD2, 0x54C4BE, 0xC084D4, 0xE4BB7D, 0xA0AEC5]
            bg = dark ? 0x101729 : 0xEFF3FA
            surface = dark ? 0x1B273B : 0xFAFCFF
            accent = dark ? 0x9DC5FF : 0x315A9B
        case .custom:
            hues = Array(repeating: settings.customAccent, count: Segment.allCases.count)
            bg = Self.mix(settings.customBase, dark ? 0x080C10 : 0xFFFFFF, dark ? 0.78 : 0.91)
            surface = Self.mix(settings.customBase, dark ? 0x1C232B : 0xFFFFFF, dark ? 0.86 : 0.97)
            accent = Self.mix(settings.customAccent, dark ? 0xFFFFFF : 0x101415, dark ? 0.46 : 0.65)
        }
        // Neutral, high-contrast ink remains independent of user-selected hues.
        return Colors(background: bg, surface: surface, ink: dark ? 0xF6F2F0 : 0x1C282E,
                      muted: dark ? 0xB9C2CE : 0x46525C,
                      border: Self.mix(bg, dark ? 0xFFFFFF : 0x101415, dark ? 0.17 : 0.12),
                      accent: accent, segments: hues)
    }

    static func mix(_ a: UInt32, _ b: UInt32, _ ratio: Double) -> UInt32 {
        var result: UInt32 = 0
        for shift in [16, 8, 0] {
            let one = Double((a >> shift) & 255), two = Double((b >> shift) & 255)
            result |= UInt32((one * (1 - ratio) + two * ratio).rounded()) << shift
        }
        return result
    }

    func segmentRGB(_ segment: Segment) -> UInt32 {
        settings.segmentColors[String(segment.rawValue)] ?? colors(dark: false).segments[segment.rawValue]
    }

    private func adaptive(_ key: KeyPath<Colors, UInt32>) -> Color {
        Self.adaptive(colors(dark: false)[keyPath: key], colors(dark: true)[keyPath: key])
    }
    var background: Color { adaptive(\.background) }
    var surface: Color { adaptive(\.surface) }
    var ink: Color { adaptive(\.ink) }
    var muted: Color { adaptive(\.muted) }
    var border: Color { adaptive(\.border) }
    var accent: Color { adaptive(\.accent) }
    var sage: Color { tint(for: .daily) }
    var lavender: Color { tint(for: .weekly) }
    var peach: Color { tint(for: .commandments) }
    var destructive: Color { Self.adaptive(0x953E42, 0xD46B70) }
    func tint(for segment: Segment) -> Color {
        let rgb = segmentRGB(segment)
        return Self.adaptive(Self.mix(rgb, colors(dark: false).surface, 0.65),
                             Self.mix(rgb, colors(dark: true).surface, 0.75))
    }
    func ambientTones(for segment: Segment) -> (first: Color, second: Color) {
        let rgb = segmentRGB(segment)
        let next = Self.mix(rgb, settings.theme == .dew ? 0xD6EF39 : 0xBDBDEB, 0.36)
        return (Self.adaptive(rgb, rgb), Self.adaptive(next, next))
    }
    static func rgbColor(_ rgb: UInt32) -> Color { Color(uiColor: uiColor(rgb)) }
    static func uiColor(_ rgb: UInt32) -> UIColor {
        UIColor(red: CGFloat((rgb >> 16) & 255) / 255,
                green: CGFloat((rgb >> 8) & 255) / 255,
                blue: CGFloat(rgb & 255) / 255, alpha: 1)
    }
    static func adaptive(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(uiColor: UIColor { traits in uiColor(traits.userInterfaceStyle == .dark ? dark : light) })
    }
}

private struct SpacePaletteKey: EnvironmentKey {
    static let defaultValue = SpacePalette()
}
extension EnvironmentValues {
    var spacePalette: SpacePalette {
        get { self[SpacePaletteKey.self] }
        set { self[SpacePaletteKey.self] = newValue }
    }
}

struct SpaceButtonStyle: ButtonStyle {
    @Environment(\.spacePalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var enabled
    var fill: Color? = nil

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(palette.ink)
            .background(fill ?? palette.surface, in: Capsule())
            .opacity(enabled ? (configuration.isPressed ? 0.76 : 1) : 0.38)
            .scaleEffect(configuration.isPressed && !reduceMotion && palette.motion > 0 ? 0.94 : 1)
            .animation(reduceMotion || palette.motion == 0 ? nil : .spring(response: 0.28, dampingFraction: 0.78), value: configuration.isPressed)
    }
}

struct EmptyCard: View {
    @Environment(\.spacePalette) private var palette
    let title: String
    var detail: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(palette.ink)
            if let detail { Text(detail).font(.footnote).foregroundStyle(palette.muted) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .spaceCard(fill: palette.surface.opacity(0.64))
        .spaceListRow()
        .accessibilityElement(children: .combine)
    }
}

private struct SpaceCardModifier: ViewModifier {
    @Environment(\.spacePalette) private var palette
    let fill: Color?
    func body(content: Content) -> some View {
        content.padding(16)
            .background {
                RoundedRectangle(cornerRadius: 22).fill(fill ?? palette.surface)
                    .shadow(color: .black.opacity(0.055), radius: 10, x: 0, y: 5)
            }
            .overlay {
                RoundedRectangle(cornerRadius: 22).strokeBorder(palette.border.opacity(0.7), lineWidth: 0.75)
                    .allowsHitTesting(false)
            }
    }
}
private struct SpaceSectionTitleModifier: ViewModifier {
    @Environment(\.spacePalette) private var palette
    func body(content: Content) -> some View {
        content.font(.subheadline.weight(.semibold))
            .foregroundStyle(palette.muted)
            .textCase(nil)
            .padding(.leading, 4)
            .accessibilityAddTraits(.isHeader)
    }
}
extension View {
    func spaceCard(fill: Color? = nil) -> some View { modifier(SpaceCardModifier(fill: fill)) }
    func spaceListRow() -> some View {
        listRowInsets(EdgeInsets(top: 5, leading: 20, bottom: 5, trailing: 20))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }
    func spaceList() -> some View {
        listStyle(.plain)
            .environment(\.defaultMinListHeaderHeight, 44)
            .scrollContentBackground(.hidden)
            .background(Color.clear)
    }
    func spaceSectionTitle() -> some View { modifier(SpaceSectionTitleModifier()) }
}

// A subtle halo around headings, not around body text.
private struct TitleGlow: ViewModifier {
    @Environment(\.spacePalette) private var palette
    let segment: Segment
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        content
            .shadow(color: colorScheme == .dark ? Color.white.opacity(0.16) : .clear, radius: 3)
            .shadow(color: colorScheme == .dark ? palette.ambientTones(for: segment).first.opacity(0.30 * palette.lights) : .clear, radius: 13)
    }
}

extension View {
    func spaceTitleGlow(for segment: Segment) -> some View {
        modifier(TitleGlow(segment: segment))
    }
}

// One opaque, full-viewport surface. No oversized translated rectangles,
// clipped gradient edges, per-frame SwiftUI state updates or theme-view swaps.
struct AmbientBackground: View {
    @Environment(\.spacePalette) private var palette
    let segment: Segment
    var paused = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme
    @State private var lowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled

    var body: some View {
        AmbientLayerView(
            segment: segment,
            palette: palette,
            dark: colorScheme == .dark,
            animateColors: !reduceMotion && palette.motion > 0 && scenePhase == .active,
            drift: !paused && !reduceMotion && palette.motion > 0 && palette.lights > 0 && !lowPowerMode && scenePhase == .active
        )
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name.NSProcessInfoPowerStateDidChange)) { _ in
            lowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
    }
}

private struct AmbientLayerView: UIViewRepresentable {
    let segment: Segment
    let palette: SpacePalette
    let dark: Bool
    let animateColors: Bool
    let drift: Bool

    func makeUIView(context: Context) -> AmbientSurface {
        let view = AmbientSurface(frame: .zero)
        view.apply(segment: segment, palette: palette, dark: dark, animateColors: false, drift: drift)
        return view
    }

    func updateUIView(_ uiView: AmbientSurface, context: Context) {
        uiView.apply(segment: segment, palette: palette, dark: dark, animateColors: animateColors, drift: drift)
    }
}

private final class AmbientSurface: UIView {
    private let base = CAGradientLayer()
    private let first = CAGradientLayer()
    private let second = CAGradientLayer()
    private let lights = (0..<7).map { _ in CAGradientLayer() }
    // Normalized, nonrepeating anchor positions; tiny points never obscure text.
    private let anchors: [CGPoint] = [
        CGPoint(x: 0.13, y: 0.19), CGPoint(x: 0.75, y: 0.13),
        CGPoint(x: 0.86, y: 0.36), CGPoint(x: 0.25, y: 0.61),
        CGPoint(x: 0.68, y: 0.72), CGPoint(x: 0.13, y: 0.88),
        CGPoint(x: 0.87, y: 0.91)
    ]
    private var currentTheme: Segment?
    private var currentDark: Bool?
    private var currentPalette: SpacePalette?
    private var drifting = false
    private var lastSize: CGSize = .zero

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        clipsToBounds = true
        isOpaque = true

        base.startPoint = CGPoint(x: 0.1, y: 0)
        base.endPoint = CGPoint(x: 0.9, y: 1)
        layer.addSublayer(base)

        for (index, wash) in [first, second].enumerated() {
            wash.type = .radial
            wash.locations = [0, 0.46, 1]
            wash.startPoint = index == 0 ? CGPoint(x: 0.18, y: 0.14) : CGPoint(x: 0.83, y: 0.86)
            wash.endPoint = index == 0 ? CGPoint(x: 1.15, y: 0.90) : CGPoint(x: -0.15, y: 0.12)
            layer.addSublayer(wash)
        }

        for light in lights {
            light.type = .radial
            light.locations = [0, 0.12, 0.42, 1]
            light.startPoint = CGPoint(x: 0.5, y: 0.5)
            light.endPoint = CGPoint(x: 1, y: 1)
            layer.addSublayer(light)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        base.frame = bounds
        first.frame = bounds
        second.frame = bounds

        if bounds.size != lastSize, bounds.width > 0, bounds.height > 0 {
            lastSize = bounds.size
            for (index, light) in lights.enumerated() {
                let diameter: CGFloat = [15, 23, 18, 12, 26, 17, 21][index]
                light.bounds = CGRect(x: 0, y: 0, width: diameter, height: diameter)
                light.removeAnimation(forKey: "drift")
                light.speed = 1
                light.timeOffset = 0
                light.beginTime = 0
                light.position = lightPositions(index)[0]
            }
        }
        CATransaction.commit()
        updateDrift()
    }

    func apply(segment: Segment, palette: SpacePalette, dark: Bool, animateColors: Bool, drift: Bool) {
        if currentTheme != segment || currentDark != dark || currentPalette != palette {
            let traits = UITraitCollection(userInterfaceStyle: dark ? .dark : .light)
            let tones = palette.ambientTones(for: segment)
            let a = UIColor(tones.first).resolvedColor(with: traits)
            let b = UIColor(tones.second).resolvedColor(with: traits)
            let background = UIColor(palette.background).resolvedColor(with: traits)

            // Capture the presentation colours when a transition is interrupted.
            // Rapid swipes continue from the visible colour, never an old palette.
            let animate = animateColors && currentTheme != nil
            let bottom = background
            setColors(base, [background.cgColor, bottom.cgColor], animated: animate)
            setColors(first, [a.withAlphaComponent((dark ? 0.35 : 0.32) * palette.lights).cgColor,
                              a.withAlphaComponent(0.12 * palette.lights).cgColor,
                              a.withAlphaComponent(0).cgColor], animated: animate)
            setColors(second, [b.withAlphaComponent((dark ? 0.24 : 0.23) * palette.lights).cgColor,
                               b.withAlphaComponent(0.09 * palette.lights).cgColor,
                               b.withAlphaComponent(0).cgColor], animated: animate)

            let point = dark ? UIColor.white : a
            for (index, light) in lights.enumerated() {
                let strength = (dark ? (index.isMultiple(of: 3) ? 0.38 : 0.25) : 0.12) * palette.lights
                setColors(light, [point.withAlphaComponent(strength).cgColor,
                                  point.withAlphaComponent(strength * 0.65).cgColor,
                                  point.withAlphaComponent(strength * 0.12).cgColor,
                                  point.withAlphaComponent(0).cgColor], animated: false)
            }
            currentTheme = segment
            currentDark = dark
            currentPalette = palette
        }

        if !animateColors {
            for gradient in [base, first, second] { gradient.removeAnimation(forKey: "palette") }
        }
        drifting = drift
        updateDrift()
    }

    private func setColors(_ gradient: CAGradientLayer, _ colors: [CGColor], animated: Bool) {
        let previous = gradient.presentation()?.colors ?? gradient.colors
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        gradient.colors = colors
        CATransaction.commit()
        if animated, let previous {
            let fade = CABasicAnimation(keyPath: "colors")
            fade.fromValue = previous
            fade.toValue = colors
            fade.duration = 0.72
            fade.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            gradient.add(fade, forKey: "palette")
        } else {
            gradient.removeAnimation(forKey: "palette")
        }
    }

    private func lightPositions(_ index: Int) -> [CGPoint] {
        let anchor = anchors[index]
        let x = bounds.width * anchor.x
        let y = bounds.height * anchor.y
        let dx = bounds.width * (index.isMultiple(of: 2) ? 0.045 : 0.065)
        let dy = bounds.height * 0.027
        return [CGPoint(x: x, y: y),
                CGPoint(x: x + dx, y: y - dy),
                CGPoint(x: x + dx * 0.3, y: y - dy * 2),
                CGPoint(x: x - dx, y: y - dy * 0.5),
                CGPoint(x: x, y: y)]
    }

    private func updateDrift() {
        guard lastSize.width > 0, lastSize.height > 0 else { return }
        for (index, light) in lights.enumerated() {
            if drifting {
                if light.animation(forKey: "drift") == nil {
                    let animation = CAKeyframeAnimation(keyPath: "position")
                    animation.values = lightPositions(index).map { NSValue(cgPoint: $0) }
                    animation.calculationMode = .cubic
                    animation.duration = 34 + Double(index) * 5
                    animation.repeatCount = .infinity
                    animation.timingFunction = CAMediaTimingFunction(name: .linear)
                    light.add(animation, forKey: "drift")
                }
                if light.speed == 0 {
                    let pausedTime = light.timeOffset
                    light.speed = 1
                    light.timeOffset = 0
                    light.beginTime = 0
                    light.beginTime = light.convertTime(CACurrentMediaTime(), from: nil) - pausedTime
                }
            } else if light.speed != 0, light.animation(forKey: "drift") != nil {
                let pausedTime = light.convertTime(CACurrentMediaTime(), from: nil)
                light.speed = 0
                light.timeOffset = pausedTime
            }
        }
    }
}

extension Segment {
    var symbol: String {
        switch self {
        case .title: return "sparkle"
        case .daily: return "sun.max"
        case .weekly: return "calendar"
        case .problems: return "moon.stars"
        case .behavior: return "person.crop.circle"
        case .commandments: return "heart"
        case .ideas: return "lightbulb"
        case .archive: return "archivebox"
        }
    }
}

struct SectionEmblem: View {
    @Environment(\.spacePalette) private var palette
    let page: Segment
    let selected: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let tones = palette.ambientTones(for: page)
        ZStack {
            Circle()
                .fill(LinearGradient(colors: [palette.tint(for: page), palette.surface],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 104, height: 104)
                .overlay(Circle().strokeBorder(.white.opacity(0.35), lineWidth: 1))
                .shadow(color: tones.first.opacity(0.38), radius: 16, y: 9)
            Image(systemName: page.symbol)
                .font(.system(size: 40, weight: .light, design: .rounded))
                .foregroundStyle(palette.ink)
                .scaleEffect(selected || reduceMotion || palette.motion == 0 ? 1 : 1 - 0.22 * palette.motion)
            ZStack {
                Ellipse().stroke(palette.muted.opacity(0.36), lineWidth: 1)
                    .frame(width: 158, height: 121)
                Image(systemName: "sparkle")
                    .font(.system(size: 20))
                    .foregroundStyle(palette.ink)
                    .background(Circle().fill(palette.tint(for: page)).frame(width: 24, height: 24))
                    .offset(x: 79)
                Circle().fill(palette.ink).frame(width: 6, height: 6)
                    .offset(x: -79)
            }
            .rotationEffect(.degrees(selected || reduceMotion || palette.motion == 0 ? -29 : -29 - 36 * palette.motion))
        }
        .frame(width: 184, height: 146)
        .animation(reduceMotion || palette.motion == 0 ? nil : .spring(response: 0.40 + 0.24 * palette.motion, dampingFraction: 0.80), value: selected)
        .accessibilityHidden(true)
    }
}
