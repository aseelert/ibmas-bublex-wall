import SwiftUI
import AppKit

// MARK: - Palette

/// The Bublex "bubble" palette (the `--bx-*` variables of the web app), light and dark.
enum BX {
    private static func dynamic(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            return NSColor(hex: isDark ? dark : light)
        })
    }

    static let bg = dynamic(0xEFEEF4, 0x17171F)
    static let card = dynamic(0xFFFFFF, 0x23222F)
    static let soft = dynamic(0xF7F6FA, 0x2B2A3B)
    static let line = dynamic(0xE6E4EF, 0x3A3952)
    static let ink = dynamic(0x17162A, 0xECEBF7)
    static let ink2 = dynamic(0x4B4A63, 0xC4C3D8)
    static let mute = dynamic(0x8A89A0, 0xA5A4BE)
    static let acc = dynamic(0x4F46E5, 0x9C96FF)
    static let acc2 = dynamic(0xEEEDFD, 0x2F2D58)
    static let accInk = dynamic(0x3730A3, 0xCFCCFF)
    static let onAcc = dynamic(0xFFFFFF, 0x14122B)
    static let mint = dynamic(0xDDF3E8, 0x17382A)
    static let mintInk = dynamic(0x1F7A4D, 0x7FD9AA)
    static let butter = dynamic(0xFBF0C9, 0x3A3016)
    static let butterInk = dynamic(0x8A6512, 0xF1CF73)
    static let lilac = dynamic(0xECE5FB, 0x2E2650)
    static let lilacInk = dynamic(0x5B3FA8, 0xC3B0FA)
    static let peach = dynamic(0xFCE3DA, 0x42261C)
    static let peachInk = dynamic(0xB2482A, 0xF4A68C)
    static let alert = dynamic(0xE5484D, 0xFF8A8E)
    static let gold = Color(nsColor: NSColor(hex: 0xF2B13A))

    static let radius: CGFloat = 18

    static func display(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }
}

extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
    }
}

/// Pastel pairings: a soft fill with a readable ink on top.
enum Tone {
    case mint, butter, lilac, peach, neutral, accent

    var fill: Color {
        switch self {
        case .mint: return BX.mint
        case .butter: return BX.butter
        case .lilac: return BX.lilac
        case .peach: return BX.peach
        case .neutral: return BX.soft
        case .accent: return BX.acc2
        }
    }

    var ink: Color {
        switch self {
        case .mint: return BX.mintInk
        case .butter: return BX.butterInk
        case .lilac: return BX.lilacInk
        case .peach: return BX.peachInk
        case .neutral: return BX.mute
        case .accent: return BX.accInk
        }
    }
}

extension WallStatus {
    var tone: Tone {
        switch self {
        case .connected: return .mint
        case .connecting: return .butter
        case .paused: return .lilac
        case .blocked, .needsPassword, .unreachable, .failed: return .peach
        }
    }

    var symbol: String {
        switch self {
        case .connected: return "checkmark"
        case .connecting: return "ellipsis"
        case .paused: return "pause.fill"
        case .blocked: return "exclamationmark"
        case .needsPassword: return "key.fill"
        case .unreachable: return "wifi.slash"
        case .failed: return "xmark"
        }
    }
}

extension WallSummary {
    var tone: Tone {
        switch self {
        case .empty: return .lilac
        case .working, .partial: return .butter
        case .allUp: return .mint
        case .down, .attention: return .peach
        }
    }
}

// MARK: - The mark

/// The Bublex mark (a large ink bubble, a smaller indigo one, a highlight and a gold
/// spark) with courses of brick drawn into the large bubble: Bublex, as a wall.
struct BublexWallMark: View {
    @Environment(\.colorScheme) private var scheme
    var size: CGFloat = 40

    var body: some View {
        let dark = scheme == .dark
        Canvas { context, canvasSize in
            MarkArtwork.draw(in: &context, size: canvasSize.width, dark: dark)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

enum MarkArtwork {
    /// Draws the mark in its 40-unit artwork space, scaled to `size`.
    static func draw(in context: inout GraphicsContext, size: CGFloat, dark: Bool) {
        let k = size / 40
        let ink = Color(nsColor: NSColor(hex: dark ? 0xECEBF7 : 0x17162A))
        let card = Color(nsColor: NSColor(hex: dark ? 0x23222F : 0xFFFFFF))
        let accent = Color(nsColor: NSColor(hex: dark ? 0x9C96FF : 0x4F46E5))
        func circle(_ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat) -> Path {
            Path(ellipseIn: CGRect(x: (cx - r) * k, y: (cy - r) * k, width: 2 * r * k, height: 2 * r * k))
        }
        let big = circle(17, 21, 14)
        context.fill(big, with: .color(ink))
        var bricks = context
        bricks.clip(to: big)
        bricks.stroke(brickPath(k: k), with: .color(card.opacity(dark ? 0.32 : 0.22)), lineWidth: max(0.5, 0.75 * k))
        context.fill(circle(29.5, 9.5, 6.5), with: .color(accent))
        context.fill(circle(12, 17, 3.2), with: .color(card))
        context.fill(circle(35, 21, 2.4), with: .color(BX.gold))
    }

    /// Mortar lines of a running-bond wall covering the large bubble.
    static func brickPath(k: CGFloat) -> Path {
        var path = Path()
        let rowHeight: CGFloat = 5.6, brick: CGFloat = 9.4
        var row = 0
        var y: CGFloat = 7 + rowHeight
        while y < 35 {
            path.move(to: CGPoint(x: 3 * k, y: y * k))
            path.addLine(to: CGPoint(x: 31 * k, y: y * k))
            y += rowHeight
        }
        y = 7
        while y < 35 {
            var x: CGFloat = 3 + (row % 2 == 0 ? brick / 2 : 0)
            while x < 31 {
                path.move(to: CGPoint(x: x * k, y: y * k))
                path.addLine(to: CGPoint(x: x * k, y: (y + rowHeight) * k))
                x += brick
            }
            y += rowHeight
            row += 1
        }
        return path
    }
}

// MARK: - Menu bar glyph

enum MenuBarGlyph {
    /// The Bublex Wall logo at menu bar size: the bricked bubble, the small bubble, the
    /// highlight and the spark, nothing added. The small bubble carries the state:
    /// brand indigo while every wall is open (the logo exactly as drawn), amber while
    /// signing in or partly open, red when closed, grey when idle. `frame` bobs it
    /// while a sign-in runs.
    ///
    /// NSStatusItem draws a template image in one colour and ignores every SwiftUI
    /// tint, so this is a pre-tinted bitmap with `isTemplate = false`. That also
    /// means it cannot follow the bar's colour by itself, hence `darkBar`.
    static func image(summary: WallSummary, frame: Int, darkBar: Bool, size: CGFloat = 18) -> NSImage {
        let stateColor: NSColor
        switch summary {
        case .allUp: stateColor = NSColor(hex: darkBar ? 0x9C96FF : 0x4F46E5)
        case .working, .partial: stateColor = NSColor(hex: 0xF2B13A)
        case .down, .attention: stateColor = NSColor(hex: 0xE5484D)
        case .empty: stateColor = NSColor(hex: 0x9A99AE)
        }
        let working = summary == .working
        let step = working ? frame % 4 : 1
        let smallRadius: CGFloat = working ? [5.6, 6.5, 7.6, 6.5][step] : 6.5
        let lift: CGFloat = working ? [0.6, 0, -1.2, 0][step] : 0
        let ink = NSColor(hex: darkBar ? 0xECEBF7 : 0x17162A)
        let paper = NSColor(hex: darkBar ? 0x17162A : 0xFFFFFF)

        let image = NSImage(size: NSSize(width: size, height: size), flipped: true) { _ in
            let k = size / 40
            func oval(_ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat) -> NSBezierPath {
                NSBezierPath(ovalIn: NSRect(x: (cx - r) * k, y: (cy - r) * k, width: 2 * r * k, height: 2 * r * k))
            }
            // Nudged one unit left of the artwork so the spark is not cut at the edge.
            let big = oval(16, 22, 14)
            ink.setFill()
            big.fill()

            // Bricks: fewer and larger than in the full-size logo, so the courses
            // still read at 18 points.
            NSGraphicsContext.saveGraphicsState()
            big.addClip()
            let mortar = NSBezierPath()
            mortar.lineWidth = max(0.5, 1.5 * k)
            let rowHeight: CGFloat = 7, brick: CGFloat = 11
            var y: CGFloat = 8 + rowHeight
            while y < 36 {
                mortar.move(to: NSPoint(x: 2 * k, y: y * k))
                mortar.line(to: NSPoint(x: 30 * k, y: y * k))
                y += rowHeight
            }
            y = 8
            var row = 0
            while y < 36 {
                var x: CGFloat = 2 + (row % 2 == 0 ? brick * 0.55 : 0)
                while x < 30 {
                    mortar.move(to: NSPoint(x: x * k, y: y * k))
                    mortar.line(to: NSPoint(x: x * k, y: (y + rowHeight) * k))
                    x += brick
                }
                y += rowHeight
                row += 1
            }
            paper.withAlphaComponent(darkBar ? 0.55 : 0.42).setStroke()
            mortar.stroke()
            NSGraphicsContext.restoreGraphicsState()

            paper.setFill()
            oval(11, 18, 3.2).fill()

            // A gap around the small bubble, cut clear so it works on any bar.
            NSGraphicsContext.current?.compositingOperation = .clear
            oval(28.5, 10.5 + lift, smallRadius + 1.5).fill()
            NSGraphicsContext.current?.compositingOperation = .sourceOver
            stateColor.setFill()
            oval(28.5, 10.5 + lift, smallRadius).fill()

            NSColor(hex: 0xF2B13A).setFill()
            oval(34.5, 22, 2.4).fill()
            return true
        }
        image.isTemplate = false
        image.accessibilityDescription = "Bublex Wall: \(summary.title)"
        return image
    }

    /// Whether the menu bar currently wants light artwork. The bar follows the
    /// wallpaper as well as the system appearance, so the status bar's own window is
    /// asked first.
    @MainActor
    static func menuBarIsDark() -> Bool {
        let statusWindow = NSApp.windows.first { $0.className.contains("StatusBar") }
        let appearance = statusWindow?.effectiveAppearance ?? NSApp.effectiveAppearance
        let match = appearance.bestMatch(from: [.aqua, .darkAqua, .vibrantLight, .vibrantDark])
        return match == .darkAqua || match == .vibrantDark
    }
}

// MARK: - Bubbles in motion

/// Bubbles that rise and fade: the waiting animation of the Bublex web app.
struct FlowingBubbles: View {
    var count = 12
    var tint: Color = BX.acc
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Bubble {
        let x: Double, size: Double, speed: Double, offset: Double
    }

    private var bubbles: [Bubble] {
        (0..<count).map { index in
            let seed = Double(index)
            return Bubble(x: sin(seed * 12.9898) * 0.5 + 0.5,
                          size: 6 + (cos(seed * 4.1) * 0.5 + 0.5) * 16,
                          speed: 0.07 + (sin(seed * 2.3) * 0.5 + 0.5) * 0.08,
                          offset: sin(seed * 7.7) * 0.5 + 0.5)
        }
    }

    var body: some View {
        let bubbles = self.bubbles
        TimelineView(.animation(paused: reduceMotion)) { timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate
            Canvas { context, size in
                for (index, bubble) in bubbles.enumerated() {
                    let progress = (time * bubble.speed + bubble.offset).truncatingRemainder(dividingBy: 1)
                    let sway = sin(time * 0.8 + Double(index)) * 8
                    let rect = CGRect(x: bubble.x * size.width + sway - bubble.size / 2,
                                      y: size.height * (1.1 - progress * 1.2) - bubble.size / 2,
                                      width: bubble.size, height: bubble.size)
                    context.opacity = sin(progress * .pi) * 0.34
                    context.fill(Path(ellipseIn: rect), with: .color(tint))
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Three bubbles taking turns to rise: the inline "working" indicator.
struct BubbleDots: View {
    var color: Color = BX.butterInk
    var dot: CGFloat = 4
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate
            HStack(spacing: dot * 0.75) {
                ForEach(0..<3, id: \.self) { index in
                    let wave = (sin(time * 5 - Double(index) * 0.9) + 1) / 2
                    Circle()
                        .fill(color)
                        .frame(width: dot, height: dot)
                        .scaleEffect(0.7 + wave * 0.5)
                        .offset(y: -wave * dot * 0.7)
                        .opacity(0.45 + wave * 0.55)
                }
            }
        }
        .frame(width: dot * 4.5, height: dot * 2.4)
        .accessibilityHidden(true)
    }
}

/// The round status badge in front of a wall: pastel bubble, state symbol, and a
/// slow ripple while the wall is open.
struct StatusBubble: View {
    let status: WallStatus
    var size: CGFloat = 32
    @State private var ripple = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if status == .connected && !reduceMotion {
                Circle()
                    .stroke(status.tone.ink.opacity(0.35), lineWidth: 1.5)
                    .scaleEffect(ripple ? 1.32 : 0.92)
                    .opacity(ripple ? 0 : 0.9)
                    .animation(.easeOut(duration: 2.4).repeatForever(autoreverses: false), value: ripple)
            }
            Circle().fill(status.tone.fill)
            if status == .connecting {
                BubbleDots(color: status.tone.ink, dot: size * 0.13)
            } else {
                Image(systemName: status.symbol)
                    .font(.system(size: size * 0.4, weight: .bold))
                    .foregroundStyle(status.tone.ink)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .frame(width: size, height: size)
        .animation(.spring(response: 0.35, dampingFraction: 0.7), value: status)
        .onAppear { ripple = true }
        .accessibilityLabel(status.title)
    }
}

// MARK: - Controls

struct Pill: View {
    let text: String
    var tone: Tone = .neutral
    var busy = false

    var body: some View {
        HStack(spacing: 5) {
            if busy { BubbleDots(color: tone.ink, dot: 3) }
            Text(text)
                .font(.system(size: 11, weight: .semibold))
                .lineLimit(1)
        }
        .foregroundStyle(tone.ink)
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(Capsule().fill(tone.fill))
        .fixedSize()
    }
}

struct BXCard: ViewModifier {
    var padding: CGFloat = 12
    var radius: CGFloat = BX.radius

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(BX.card)
                    .shadow(color: .black.opacity(0.05), radius: 7, y: 3)
                    .shadow(color: .black.opacity(0.04), radius: 1, y: 1)
            )
    }
}

extension View {
    func bxCard(padding: CGFloat = 12, radius: CGFloat = BX.radius) -> some View {
        modifier(BXCard(padding: padding, radius: radius))
    }
}

struct BXButtonStyle: ButtonStyle {
    enum Kind { case primary, soft, danger }
    var kind: Kind = .soft
    var compact = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let fill: Color = kind == .primary ? BX.acc : (kind == .danger ? BX.peach : BX.soft)
        let ink: Color = kind == .primary ? BX.onAcc : (kind == .danger ? BX.peachInk : BX.ink)
        return configuration.label
            .font(.system(size: compact ? 11.5 : 12.5, weight: .semibold))
            .foregroundStyle(ink)
            .padding(.horizontal, compact ? 10 : 14)
            .padding(.vertical, compact ? 5 : 7)
            .background(
                Capsule().fill(fill)
                    .overlay(Capsule().strokeBorder(kind == .soft ? BX.line : .clear, lineWidth: 1))
            )
            .opacity(isEnabled ? (configuration.isPressed ? 0.75 : 1) : 0.45)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .contentShape(Capsule())
    }
}

/// A round icon-only button with a hover bubble behind it.
struct IconBubbleButton: View {
    let systemImage: String
    let help: String
    var tint: Color = BX.ink2
    var size: CGFloat = 26
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: size * 0.46, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: size, height: size)
                .background(Circle().fill(hovering ? BX.acc2 : BX.soft))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
        .help(help)
        .accessibilityLabel(help)
    }
}

struct BXToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 10) {
            configuration.label
            Button {
                configuration.isOn.toggle()
            } label: {
                Capsule()
                    .fill(configuration.isOn ? BX.acc : BX.line)
                    .frame(width: 34, height: 20)
                    .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                        Circle()
                            .fill(.white)
                            .shadow(color: .black.opacity(0.18), radius: 1, y: 1)
                            .padding(2)
                    }
                    .animation(.spring(response: 0.25, dampingFraction: 0.75), value: configuration.isOn)
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityValue(configuration.isOn ? "on" : "off")
        }
    }
}

/// A text field in the Bublex look: soft fill, hairline border, accent ring on focus.
struct BXField: View {
    let placeholder: String
    @Binding var text: String
    var monospaced = false
    @FocusState private var focused: Bool

    var body: some View {
        TextField(placeholder, text: $text)
            .focused($focused)
            .bxFieldChrome(focused: focused, monospaced: monospaced)
    }
}

extension View {
    func bxFieldChrome(focused: Bool, monospaced: Bool = false) -> some View {
        self
            .textFieldStyle(.plain)
            .font(.system(size: 12.5, design: monospaced ? .monospaced : .default))
            .foregroundStyle(BX.ink)
            .autocorrectionDisabled()
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(BX.soft)
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(focused ? BX.acc : BX.line, lineWidth: focused ? 1.5 : 1))
            )
            .animation(.easeOut(duration: 0.12), value: focused)
    }
}

/// A row of capsules, one selected: the Bublex stand-in for a segmented control.
struct ChipPicker<Value: Hashable>: View {
    let options: [(value: Value, label: String)]
    @Binding var selection: Value

    var body: some View {
        HStack(spacing: 4) {
            ForEach(options, id: \.value) { option in
                let selected = option.value == selection
                Button(option.label) { selection = option.value }
                    .buttonStyle(.plain)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(selected ? BX.onAcc : BX.ink2)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(selected ? BX.acc : BX.soft)
                        .overlay(Capsule().strokeBorder(selected ? .clear : BX.line, lineWidth: 1)))
                    .contentShape(Capsule())
                    .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .animation(.easeOut(duration: 0.15), value: selection)
    }
}
