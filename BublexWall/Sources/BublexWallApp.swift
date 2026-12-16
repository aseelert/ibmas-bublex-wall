import SwiftUI
import AppKit
import Combine

enum SettingsWindow {
    static let id = "settings-window"
}

@main
struct BublexWallApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var manager = BublexWallApp.makeManager()

    @MainActor
    private static func makeManager() -> WallManager {
        let preview = ScreenshotRenderer.isRequested || ScreenshotRenderer.isDemo
        let manager = WallManager(preview: preview)
        if ScreenshotRenderer.isDemo { manager.loadPreview(ScreenshotRenderer.demoWalls()) }
        return manager
    }

    var body: some Scene {
        // .window (not .menu) style: a real panel we can make opaque. The native menu
        // forces content onto the system's translucent material, which washes out
        // every custom colour.
        MenuBarExtra {
            MenuPanelHost(manager: manager)
        } label: {
            StatusItemLabel(manager: manager)
        }
        .menuBarExtraStyle(.window)

        // `Window`, not `WindowGroup`: exactly one Settings window, so opening it again
        // brings the existing one forward instead of spawning a copy.
        Window("Bublex Wall Settings", id: SettingsWindow.id) {
            SettingsView(manager: manager)
                .alwaysOnTop()
        }
        .defaultPosition(.center)
        .windowResizability(.contentSize)
        .commands {
            CommandGroup(replacing: .newItem) {}
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        guard ScreenshotRenderer.isRequested else { return }
        ScreenshotRenderer.run()
        NSApp.terminate(nil)
    }
}

/// Opens (or refocuses) Settings and brings the app in front. A menu bar app does not
/// come forward just because one of its windows opened.
private struct SettingsOpener {
    let manager: WallManager
    let openWindow: OpenWindowAction

    @MainActor
    func callAsFunction(_ wall: UUID?) {
        if let wall { manager.settingsSelection = wall }
        NSApp.activate()
        openWindow(id: SettingsWindow.id)
    }
}

private struct MenuPanelHost: View {
    @ObservedObject var manager: WallManager
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        MenuPanelView(manager: manager) { wall in
            SettingsOpener(manager: manager, openWindow: openWindow)(wall)
        }
    }
}

/// The menu bar icon: the Bublex Wall logo. Its small bubble shows the state of all
/// walls together and bobs while a sign-in is running.
private struct StatusItemLabel: View {
    @ObservedObject var manager: WallManager
    @Environment(\.openWindow) private var openWindow
    @State private var frame = 0
    @State private var darkBar = false
    private let clock = Timer.publish(every: 0.32, tolerance: 0.05, on: .main, in: .common).autoconnect()

    var body: some View {
        Image(nsImage: MenuBarGlyph.image(summary: manager.summary, frame: frame, darkBar: darkBar))
            .onReceive(clock) { _ in
                if manager.summary == .working { frame += 1 }
                // The bar changes colour with the wallpaper and the appearance, and
                // a pre-tinted image has to be redrawn to follow it.
                let dark = MenuBarGlyph.menuBarIsDark()
                if dark != darkBar { darkBar = dark }
            }
            // A refused password opens Settings on that wall right away.
            .onChange(of: manager.attentionWallID) { _, wall in
                if let wall { SettingsOpener(manager: manager, openWindow: openWindow)(wall) }
            }
            .onAppear {
                darkBar = MenuBarGlyph.menuBarIsDark()
                if let wall = manager.attentionWallID { SettingsOpener(manager: manager, openWindow: openWindow)(wall) }
            }
    }
}

// MARK: - Always on top

/// Keeps the Settings window above other apps' windows. `NSApp.activate()` only wins
/// the front spot once; a normal-level window sinks as soon as another app is clicked.
private struct AlwaysOnTopWindow: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { configure(view.window) }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async { configure(nsView.window) }
    }

    private func configure(_ window: NSWindow?) {
        guard let window, window.level != .floating else { return }
        window.level = .floating
        // .floating only orders within the current Space. Without these the window
        // disappears when the user changes Space or another app goes full screen.
        window.collectionBehavior.formUnion([.canJoinAllSpaces, .fullScreenAuxiliary])
    }
}

extension View {
    func alwaysOnTop() -> some View {
        background(AlwaysOnTopWindow())
    }
}
