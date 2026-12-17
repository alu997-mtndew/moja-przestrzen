import SwiftUI
import UIKit

enum SpacePalette {
    static let background = adaptive(0xF7F4EF, 0x101A20)
    static let surface = adaptive(0xFFFEFA, 0x1C292F)
    static let ink = adaptive(0x1C3437, 0xF1EEE7)
    static let muted = adaptive(0x465054, 0xBAC4C3)
    static let border = adaptive(0xE5DED4, 0x3B4749)
    static let sage = adaptive(0xC5DECF, 0x304C46)
    static let lavender = adaptive(0xE2DAF4, 0x443B56)
    static let peach = adaptive(0xF5D6CA, 0x553C41)
    static let accent = adaptive(0x406052, 0xC4D9C1)
    static let destructive = adaptive(0x953E42, 0xA54B50)

    static func tint(for segment: Segment) -> Color {
        switch segment {
        case .title, .daily, .archive: sage
        case .weekly, .ideas: lavender
        case .problems, .behavior, .commandments: peach
        }
    }

    // Each segment gets its own pair of restrained colours.
    // These are purely visual: persisted Segment and NoteKind identities stay unchanged.
    static func ambientTones(for segment: Segment) -> (first: Color, second: Color) {
        switch segment {
        case .title:
            return (adaptive(0xBBD0C7, 0x36554C), adaptive(0xD4CADC, 0x514661))
        case .daily:
            return (adaptive(0xA6CBAF, 0x345D49), adaptive(0xC6D9BB, 0x496548))
        case .weekly:
            return (adaptive(0xC2B6E9, 0x514574), adaptive(0xDDC8E8, 0x634A6A))
        case .problems:
            return (adaptive(0xB4C7E4, 0x395575), adaptive(0xC5D8DB, 0x3E6265))
        case .behavior:
            return (adaptive(0xA3D1CE, 0x285F62), adaptive(0xC7DAC8, 0x48664B))
        case .commandments:
            return (adaptive(0xE2B8C6, 0x754459), adaptive(0xE6CFD6, 0x63445C))
        case .ideas:
            return (adaptive(0xE8D0A7, 0x776038), adaptive(0xE4C6B3, 0x754F43))
        case .archive:
            return (adaptive(0xB8CED7, 0x3A5867), adaptive(0xCDD3DB, 0x4B5268))
        }
    }

    private static func adaptive(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            let rgb = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(
                red: CGFloat((rgb >> 16) & 255) / 255,
                green: CGFloat((rgb >> 8) & 255) / 255,
                blue: CGFloat(rgb & 255) / 255,
                alpha: 1
            )
        })
    }
}

struct SpaceButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var enabled
    var fill = SpacePalette.surface

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(SpacePalette.ink)
            .background(fill, in: Capsule())
            .opacity(enabled ? (configuration.isPressed ? 0.76 : 1) : 0.38)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.94 : 1)
            .animation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.78), value: configuration.isPressed)
    }
}

struct EmptyCard: View {
    let title: String
    var detail: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(SpacePalette.ink)
            if let detail { Text(detail).font(.footnote).foregroundStyle(SpacePalette.muted) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .spaceCard(fill: SpacePalette.surface.opacity(0.64))
        .spaceListRow()
        .accessibilityElement(children: .combine)
    }
}

extension View {
    func spaceCard(fill: Color = SpacePalette.surface) -> some View {
        padding(16)
            .background {
                RoundedRectangle(cornerRadius: 20).fill(fill)
                    .shadow(color: .black.opacity(0.055), radius: 10, x: 0, y: 5)
            }
            .overlay {
                RoundedRectangle(cornerRadius: 20).strokeBorder(SpacePalette.border.opacity(0.7), lineWidth: 0.75)
                    .allowsHitTesting(false)
            }
    }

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

    func spaceSectionTitle() -> some View {
        font(.subheadline.weight(.semibold))
            .foregroundStyle(SpacePalette.muted)
            .textCase(nil)
            .padding(.leading, 4)
            .accessibilityAddTraits(.isHeader)
    }
}


// A subtle halo around headings, not around body text.
private struct TitleGlow: ViewModifier {
    let segment: Segment
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        content
            .shadow(color: colorScheme == .dark ? Color.white.opacity(0.16) : .clear, radius: 3)
            .shadow(color: colorScheme == .dark ? SpacePalette.ambientTones(for: segment).first.opacity(0.70) : .clear, radius: 13)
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
    let segment: Segment
    var paused = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme
    @State private var lowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled

    var body: some View {
        AmbientLayerView(
            segment: segment,
            dark: colorScheme == .dark,
            animateColors: !reduceMotion && scenePhase == .active,
            drift: !paused && !reduceMotion && !lowPowerMode && scenePhase == .active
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
    let dark: Bool
    let animateColors: Bool
    let drift: Bool

    func makeUIView(context: Context) -> AmbientSurface {
        let view = AmbientSurface(frame: .zero)
        view.apply(segment: segment, dark: dark, animateColors: false, drift: drift)
        return view
    }

    func updateUIView(_ uiView: AmbientSurface, context: Context) {
        uiView.apply(segment: segment, dark: dark, animateColors: animateColors, drift: drift)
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

    func apply(segment: Segment, dark: Bool, animateColors: Bool, drift: Bool) {
        if currentTheme != segment || currentDark != dark {
            let traits = UITraitCollection(userInterfaceStyle: dark ? .dark : .light)
            let tones = SpacePalette.ambientTones(for: segment)
            let a = UIColor(tones.first).resolvedColor(with: traits)
            let b = UIColor(tones.second).resolvedColor(with: traits)
            let background = UIColor(SpacePalette.background).resolvedColor(with: traits)

            // Capture the presentation colours when a transition is interrupted.
            // Rapid swipes continue from the visible colour, never an old palette.
            let animate = animateColors && currentTheme != nil
            let bottom = background
            setColors(base, [background.cgColor, bottom.cgColor], animated: animate)
            setColors(first, [a.withAlphaComponent(dark ? 0.51 : 0.49).cgColor,
                              a.withAlphaComponent(0.12).cgColor,
                              a.withAlphaComponent(0).cgColor], animated: animate)
            setColors(second, [b.withAlphaComponent(dark ? 0.42 : 0.39).cgColor,
                               b.withAlphaComponent(0.09).cgColor,
                               b.withAlphaComponent(0).cgColor], animated: animate)

            let point = dark ? UIColor.white : a
            for (index, light) in lights.enumerated() {
                let strength = dark ? (index.isMultiple(of: 3) ? 0.38 : 0.25) : 0.12
                setColors(light, [point.withAlphaComponent(strength).cgColor,
                                  point.withAlphaComponent(strength * 0.65).cgColor,
                                  point.withAlphaComponent(strength * 0.12).cgColor,
                                  point.withAlphaComponent(0).cgColor], animated: false)
            }
            currentTheme = segment
            currentDark = dark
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
    let page: Segment
    let selected: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let tones = SpacePalette.ambientTones(for: page)
        ZStack {
            Circle()
                .fill(LinearGradient(colors: [tones.first, tones.second],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 104, height: 104)
                .overlay(Circle().strokeBorder(.white.opacity(0.35), lineWidth: 1))
                .shadow(color: tones.first.opacity(0.38), radius: 16, y: 9)
            Image(systemName: page.symbol)
                .font(.system(size: 40, weight: .light, design: .rounded))
                .foregroundStyle(SpacePalette.ink)
                .scaleEffect(selected || reduceMotion ? 1 : 0.78)
            ZStack {
                Ellipse().stroke(SpacePalette.muted.opacity(0.36), lineWidth: 1)
                    .frame(width: 158, height: 121)
                Image(systemName: "sparkle")
                    .font(.system(size: 20))
                    .foregroundStyle(SpacePalette.ink)
                    .background(Circle().fill(tones.second).frame(width: 24, height: 24))
                    .offset(x: 79)
                Circle().fill(SpacePalette.ink).frame(width: 6, height: 6)
                    .offset(x: -79)
            }
            .rotationEffect(.degrees(selected || reduceMotion ? -29 : -65))
        }
        .frame(width: 184, height: 146)
        .animation(reduceMotion ? nil : .spring(response: 0.58, dampingFraction: 0.80), value: selected)
        .accessibilityHidden(true)
    }
}
