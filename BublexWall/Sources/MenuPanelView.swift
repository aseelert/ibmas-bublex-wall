import SwiftUI
import AppKit

/// The dropdown under the menu bar icon: one card per wall, each with its live state.
///
/// Hosted in a `.window`-style MenuBarExtra. The native `.menu` style puts content on
/// the system's translucent menu material, which washes out every custom colour; an
/// opaque panel is only possible outside it.
struct MenuPanelView: View {
    @ObservedObject var manager: WallManager
    let openSettings: (UUID?) -> Void
    @State private var copied = false
    @State private var panel = WindowBox()

    var body: some View {
        VStack(spacing: 10) {
            header
            if manager.profiles.isEmpty {
                emptyState
            } else {
                wallList
            }
            footer
        }
        .padding(12)
        .frame(width: 348)
        .background(BX.bg)
        .background(WindowReader(box: panel))
    }

    // MARK: Header

    private var header: some View {
        let summary = manager.summary
        return HStack(spacing: 10) {
            BublexWallMark(size: 36)
            VStack(alignment: .leading, spacing: 1) {
                Text("Bublex Wall")
                    .font(BX.display(16, .bold))
                    .foregroundStyle(BX.ink)
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(BX.mute)
                    .lineLimit(1)
            }
            Spacer(minLength: 6)
            Pill(text: summary.title, tone: summary.tone, busy: summary == .working)
                .animation(.easeOut(duration: 0.2), value: summary)
        }
        .padding(.horizontal, 4)
        .padding(.top, 2)
        .background {
            if summary == .working {
                FlowingBubbles(count: 9)
                    .padding(-12)
                    .transition(.opacity)
            }
        }
    }

    private var subtitle: String {
        if !manager.networkAvailable { return "No network connection" }
        let enabled = manager.profiles.filter(\.isEnabled).count
        let total = manager.profiles.count
        if total == 0 { return "No walls yet" }
        if enabled == 0 { return "All walls paused" }
        return enabled == total ? "Keeping \(total) wall\(total == 1 ? "" : "s") open"
                                : "Keeping \(enabled) of \(total) walls open"
    }

    // MARK: Walls

    private var wallList: some View {
        ScrollView {
            VStack(spacing: 8) {
                ForEach(manager.profiles) { profile in
                    WallCard(profile: profile,
                             state: manager.state(for: profile.id),
                             setEnabled: { manager.setEnabled(profile.id, $0) },
                             reconnect: { manager.connect(profile.id, reason: "Signing in") },
                             openPortal: { open(profile.baseURL) },
                             edit: {
                                 closeMenu()
                                 openSettings(profile.id)
                             })
                }
            }
            .padding(.vertical, 1)
        }
        .scrollIndicators(.never)
        .frame(maxHeight: 392)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var emptyState: some View {
        ZStack {
            FlowingBubbles(count: 10)
            VStack(spacing: 8) {
                Text("No walls yet")
                    .font(BX.display(15))
                    .foregroundStyle(BX.ink)
                Text("Add the sign-in page of a firewall and Bublex Wall keeps it open for you.")
                    .font(.system(size: 12))
                    .foregroundStyle(BX.ink2)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Add a wall") {
                    closeMenu()
                    openSettings(nil)
                }
                .buttonStyle(BXButtonStyle(kind: .primary))
                .padding(.top, 2)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 22)
        }
        .frame(maxWidth: .infinity)
        .bxCard(padding: 0)
        .clipShape(RoundedRectangle(cornerRadius: BX.radius, style: .continuous))
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 6) {
            Button("Reconnect all") {
                manager.revalidateAll(reason: "Signing in", force: true)
            }
            .buttonStyle(BXButtonStyle(kind: .soft, compact: true))
            .keyboardShortcut("r")
            .disabled(!manager.profiles.contains(where: \.isEnabled))
            .help("Sign in to every wall again (⌘R)")

            Button("Settings…") {
                closeMenu()
                openSettings(nil)
            }
            .buttonStyle(BXButtonStyle(kind: .soft, compact: true))
            .keyboardShortcut(",")

            Spacer(minLength: 4)

            IconBubbleButton(systemImage: copied ? "checkmark" : "doc.on.clipboard",
                             help: copied ? "Copied" : "Copy diagnostics",
                             tint: copied ? BX.mintInk : BX.ink2) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(manager.diagnosticsSummary(), forType: .string)
                copied = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { copied = false }
            }
            IconBubbleButton(systemImage: "power", help: "Quit Bublex Wall (⌘Q)") {
                NSApplication.shared.terminate(nil)
            }
            .keyboardShortcut("q")
        }
        .padding(.horizontal, 2)
    }

    private func open(_ address: String) {
        guard let url = URL(string: address) else { return }
        NSWorkspace.shared.open(url)
        closeMenu()
    }

    /// `.menuBarExtraStyle(.window)` hosts a real window, which does not dismiss
    /// itself on a click the way a native menu does. The panel's own window is
    /// closed, not whichever window happens to be key.
    private func closeMenu() {
        (panel.window ?? NSApp.keyWindow)?.close()
    }
}

// MARK: - One wall

private struct WallCard: View {
    let profile: WallProfile
    let state: WallState
    let setEnabled: (Bool) -> Void
    let reconnect: () -> Void
    let openPortal: () -> Void
    let edit: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            StatusBubble(status: state.status)
                .padding(.top, 1)

            VStack(alignment: .leading, spacing: 2) {
                Text(profile.displayName)
                    .font(BX.display(13.5))
                    .foregroundStyle(BX.ink)
                    .lineLimit(1)
                Text(profile.address)
                    .font(.system(size: 11))
                    .foregroundStyle(BX.mute)
                    // A long host name wraps instead of losing its middle.
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .fixedSize(horizontal: false, vertical: true)
                    .help(profile.address)
                statusLine
                    .padding(.top, 1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .trailing, spacing: 7) {
                Toggle("", isOn: Binding(get: { profile.isEnabled }, set: setEnabled))
                    .toggleStyle(BXToggleStyle())
                    .labelsHidden()
                    .help(profile.isEnabled ? "Pause this wall" : "Keep this wall signed in")
                    .accessibilityLabel("Keep \(profile.displayName) signed in")
                // Always laid out, only faded: the card must not jump on hover, and
                // the buttons stay reachable from the keyboard.
                HStack(spacing: 4) {
                    IconBubbleButton(systemImage: "arrow.clockwise", help: "Sign in again", size: 22, action: reconnect)
                        .disabled(!profile.isEnabled)
                    IconBubbleButton(systemImage: "arrow.up.forward", help: "Open the portal in your browser", size: 22, action: openPortal)
                    IconBubbleButton(systemImage: "slider.horizontal.3", help: "Edit this wall", size: 22, action: edit)
                }
                .opacity(hovering ? 1 : 0)
                .animation(.easeOut(duration: 0.15), value: hovering)
            }
        }
        .bxCard(padding: 11)
        .onHover { hovering = $0 }
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private var statusLine: some View {
        // Relative times ("3 min ago") have to move on their own.
        TimelineView(.periodic(from: .now, by: 10)) { timeline in
            let now = timeline.date
            switch state.status {
            case .connected:
                Text(connectedText(now))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(BX.mintInk)
                    .lineLimit(2)
            case .connecting:
                Text(state.detail ?? "Signing in")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(BX.butterInk)
                    .lineLimit(1)
            case .paused:
                Text("Paused")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(BX.lilacInk)
            case .needsPassword:
                VStack(alignment: .leading, spacing: 5) {
                    Text(state.detail ?? "The password was not accepted.")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(BX.peachInk)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Update password…", action: edit)
                        .buttonStyle(BXButtonStyle(kind: .danger, compact: true))
                }
            case .blocked, .unreachable, .failed:
                Text(problemText(now))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(BX.peachInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func connectedText(_ now: Date) -> String {
        var parts: [String] = []
        if let signIn = state.lastSignIn { parts.append("Signed in \(RelativeTime.ago(signIn, now: now))") }
        if let verified = state.lastVerified, now.timeIntervalSince(verified) >= 10,
           state.lastSignIn.map({ verified.timeIntervalSince($0) > 5 }) ?? true {
            parts.append("checked \(RelativeTime.ago(verified, now: now))")
        }
        return parts.isEmpty ? "Signed in" : parts.joined(separator: " · ")
    }

    private func problemText(_ now: Date) -> String {
        let message = state.detail ?? state.status.title
        guard let next = state.nextRetry else { return message }
        return "\(message) Next try \(RelativeTime.until(next, now: now))."
    }
}

/// Remembers the window a view sits in, without invalidating the view.
private final class WindowBox {
    weak var window: NSWindow?
}

private struct WindowReader: NSViewRepresentable {
    let box: WindowBox

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { box.window = view.window }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async { box.window = nsView.window }
    }
}
