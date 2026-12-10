import SwiftUI
import UIKit

enum SpacePalette {
    static let background = adaptive(0xF7F4EF, 0x1B2123)
    static let surface = adaptive(0xFFFDF9, 0x242C2F)
    static let ink = adaptive(0x353D42, 0xF1EEE7)
    static let muted = adaptive(0x465054, 0xBAC4C3)
    static let border = adaptive(0xE5DED4, 0x3B4749)
    static let sage = adaptive(0xB6C7B0, 0x35473C)
    static let lavender = adaptive(0xDAD1E9, 0x453D55)
    static let peach = adaptive(0xE6C6BE, 0x503C3B)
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
            .background(fill, in: RoundedRectangle(cornerRadius: 16))
            .opacity(enabled ? (configuration.isPressed ? 0.76 : 1) : 0.38)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: configuration.isPressed)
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
                    .shadow(color: .black.opacity(0.04), radius: 5, x: 0, y: 2)
            }
            .overlay {
                RoundedRectangle(cornerRadius: 20).strokeBorder(SpacePalette.border, lineWidth: 1)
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


// Native compositing animations replace the old 15 Hz TimelineView.
// Only the active theme and (briefly) the outgoing theme are composited.
// This keeps the gradient motion fluid without updating the entire SwiftUI tree 15 times/second.
struct AmbientBackground: View {
    let segment: Segment
    var paused: Bool = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var lowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
    @State private var displayedTheme: Segment
    @State private var outgoingTheme: Segment?
    @State private var themeBlend = 1.0
    @State private var drifting = false

    init(segment: Segment, paused: Bool = false) {
        self.segment = segment
        self.paused = paused
        _displayedTheme = State(initialValue: segment)
    }

    private var shouldDrift: Bool {
        !paused && !reduceMotion && !lowPowerMode && scenePhase == .active
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                SpacePalette.background

                if let outgoingTheme, outgoingTheme != displayedTheme {
                    themeLayer(outgoingTheme, size: geometry.size)
                        .opacity(1 - themeBlend)
                }

                themeLayer(displayedTheme, size: geometry.size)
                    .opacity(themeBlend)
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .clipped()
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear { updateDrift() }
        .onChange(of: segment) { destination in
            guard destination != displayedTheme else { return }
            // Prevent the parent page spring from affecting colour setup.
            withTransaction(Transaction(animation: nil)) {
                outgoingTheme = displayedTheme
                displayedTheme = destination
                themeBlend = 0
            }
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.86)) {
                themeBlend = 1
            }
        }
        .onChange(of: shouldDrift) { _ in updateDrift() }
        .onChange(of: reduceMotion) { isEnabled in
            if isEnabled {
                withTransaction(Transaction(animation: nil)) { themeBlend = 1 }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name.NSProcessInfoPowerStateDidChange)) { _ in
            lowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
    }

    private func themeLayer(_ page: Segment, size: CGSize) -> some View {
        let tones = SpacePalette.ambientTones(for: page)
        let radius = max(size.width, size.height) * 0.73

        return ZStack {
            RadialGradient(
                colors: [tones.first.opacity(0.46), tones.first.opacity(0.16), .clear],
                center: .center,
                startRadius: 0,
                endRadius: radius
            )
            .frame(width: size.width * 1.55, height: size.height * 1.42)
            .position(
                x: size.width * (drifting ? 0.38 : 0.23),
                y: size.height * (drifting ? 0.26 : 0.17)
            )

            RadialGradient(
                colors: [tones.second.opacity(0.36), tones.second.opacity(0.11), .clear],
                center: .center,
                startRadius: 0,
                endRadius: radius
            )
            .frame(width: size.width * 1.55, height: size.height * 1.42)
            .position(
                x: size.width * (drifting ? 0.71 : 0.87),
                y: size.height * (drifting ? 0.78 : 0.90)
            )
        }
        .frame(width: size.width, height: size.height)
    }

    private func updateDrift() {
        if shouldDrift {
            // Long, very gentle GPU-friendly gradient movement.
            withAnimation(.easeInOut(duration: 19).repeatForever(autoreverses: true)) {
                drifting = true
            }
        } else {
            withTransaction(Transaction(animation: nil)) {
                drifting = false
            }
        }
    }
}
