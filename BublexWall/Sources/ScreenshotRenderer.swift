import SwiftUI
import AppKit

/// `--render-screenshots`: draws the real views with fixed demo data into PNG files
/// and quits. The app has no Dock icon or regular window for a screenshot tool to
/// grab, and this keeps the README pictures free of real hosts and names. Nothing in
/// this mode touches the Keychain, UserDefaults or the network.
@MainActor
enum ScreenshotRenderer {
    nonisolated static var isRequested: Bool { CommandLine.arguments.contains("--render-screenshots") }
    /// `--demo`: the normal app, but on the same fixed demo walls. For trying the
    /// interface without the Keychain, saved settings or any network traffic.
    nonisolated static var isDemo: Bool { CommandLine.arguments.contains("--demo") }

    static func run() {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("bublex-wall-screenshots")
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let manager = WallManager(preview: true)
        manager.loadPreview(demoWalls())
        let empty = WallManager(preview: true)

        for dark in [false, true] {
            let suffix = dark ? "-dark" : ""
            render(MenuPanelView(manager: manager, openSettings: { _ in }), corner: 14,
                   to: directory.appendingPathComponent("menu-panel\(suffix).png"), dark: dark)
            render(SettingsView(manager: manager, initialTab: .walls), corner: 12,
                   to: directory.appendingPathComponent("settings-walls\(suffix).png"), dark: dark)
            render(SettingsView(manager: manager, initialTab: .general), corner: 12,
                   to: directory.appendingPathComponent("settings-general\(suffix).png"), dark: dark)
            render(SettingsView(manager: manager, initialTab: .activity), corner: 12,
                   to: directory.appendingPathComponent("settings-activity\(suffix).png"), dark: dark)
            render(MenuPanelView(manager: empty, openSettings: { _ in }), corner: 14,
                   to: directory.appendingPathComponent("menu-panel-empty\(suffix).png"), dark: dark)
            render(glyphStrip(dark: dark), corner: 10,
                   to: directory.appendingPathComponent("menu-bar-icons\(suffix).png"), dark: dark)
        }
        print("Screenshots written to \(directory.path)")
    }

    static func demoWalls() -> [(WallProfile, WallState)] {
        func wall(_ name: String, _ host: String, _ port: String, enabled: Bool = true) -> WallProfile {
            var profile = WallProfile()
            profile.name = name
            profile.host = host
            profile.port = port
            profile.username = "alex"
            profile.isEnabled = enabled
            return profile
        }
        let now = Date()
        var office = wall("IBM firewall", "fw-office.example.com", "6081")
        office.probeTarget = "build.intranet.example.com:443"
        return [
            (office, WallState(status: .connected, lastSignIn: now.addingTimeInterval(-250),
                               lastVerified: now.addingTimeInterval(-22), latencyMs: 18)),
            (wall("Lab network", "fw-lab.example.com", "6082"),
             WallState(status: .connecting, detail: "Network changed", startedAt: now)),
            (wall("Staging portal", "staging-fw.example.com", "6082"),
             WallState(status: .unreachable, detail: "The portal cannot be reached on this network.",
                       attempts: 4, nextRetry: now.addingTimeInterval(41))),
            (wall("Partner DMZ", "dmz-gate.example.com", "443", enabled: false), WallState(status: .paused))
        ]
    }

    /// The menu bar icon in each state, on a bar of the matching colour, at real
    /// size and enlarged.
    private static func glyphStrip(dark: Bool) -> some View {
        let states: [(WallSummary, String)] = [(.allUp, "All open"), (.working, "Signing in"), (.partial(up: 1, of: 2), "Some open"),
                                               (.down, "Closed"), (.empty, "Idle")]
        return HStack(spacing: 22) {
            ForEach(0..<states.count, id: \.self) { index in
                VStack(spacing: 7) {
                    Image(nsImage: MenuBarGlyph.image(summary: states[index].0, frame: 2, darkBar: dark, size: 54))
                    Image(nsImage: MenuBarGlyph.image(summary: states[index].0, frame: 2, darkBar: dark))
                    Text(states[index].1).font(.system(size: 10, weight: .medium)).fixedSize()
                        .foregroundStyle(dark ? Color.white.opacity(0.8) : Color.black.opacity(0.7))
                }
            }
        }
        .padding(18)
        .background(dark ? Color(nsColor: NSColor(hex: 0x2A2A33)) : Color(nsColor: NSColor(hex: 0xE4E4EA)))
    }

    private static func render<Content: View>(_ view: Content, corner: CGFloat, to url: URL, dark: Bool) {
        let content = view
            .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
            .environment(\.colorScheme, dark ? .dark : .light)
        let hosting = NSHostingView(rootView: content)
        let window = NSWindow(contentRect: NSRect(x: -20000, y: -20000, width: 100, height: 100),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.contentView = hosting
        window.setContentSize(hosting.fittingSize)
        window.orderFrontRegardless()
        // Let onAppear, state changes and layout settle before the picture is taken.
        RunLoop.current.run(until: Date().addingTimeInterval(0.7))
        window.setContentSize(hosting.fittingSize)
        hosting.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.2))

        guard let bitmap = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else { return }
        hosting.cacheDisplay(in: hosting.bounds, to: bitmap)
        try? bitmap.representation(using: .png, properties: [:])?.write(to: url)
        window.orderOut(nil)
    }
}
