import SwiftUI
import UniformTypeIdentifiers

// MARK: - Draft

/// What the wall editor is working on. Kept apart from the saved profile so nothing
/// signs in with half-typed values.
struct WallDraft: Equatable {
    enum EntryMode: Hashable { case hostPort, fullURL }

    var profile: WallProfile
    var password: String
    var mode: EntryMode
    var fullURL: String
    var isNew: Bool

    init(profile: WallProfile, password: String, isNew: Bool) {
        self.profile = profile
        self.password = password
        self.isNew = isNew
        mode = profile.customLoginURL == nil ? .hostPort : .fullURL
        fullURL = profile.customLoginURL ?? (profile.host.isEmpty ? "" : profile.loginURL)
    }

    /// Full-URL text with a scheme, otherwise exactly as typed: the path and query
    /// are the point of that mode and must survive.
    private var normalizedFullURL: String? {
        let text = fullURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        return text.contains("://") ? text : "https://\(text)"
    }

    /// Host and port as the active entry mode gives them.
    var address: (host: String, port: String)? {
        switch mode {
        case .hostPort:
            let host = profile.host.trimmingCharacters(in: .whitespacesAndNewlines)
            let port = profile.port.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !host.isEmpty, UInt16(port.isEmpty ? "443" : port) != nil else { return nil }
            return (host, port.isEmpty ? "443" : port)
        case .fullURL:
            guard let parsed = WallProfile.parseAddress(fullURL) else { return nil }
            return (parsed.host, parsed.port)
        }
    }

    /// The profile this draft would save, or nil while something required is missing.
    var resolved: WallProfile? {
        guard let address else { return nil }
        var result = profile
        result.name = profile.name.trimmingCharacters(in: .whitespacesAndNewlines)
        result.username = profile.username.trimmingCharacters(in: .whitespacesAndNewlines)
        result.probeTarget = profile.probeTarget.trimmingCharacters(in: .whitespacesAndNewlines)
        result.host = address.host
        result.port = address.port
        result.customLoginURL = mode == .fullURL ? normalizedFullURL : nil
        guard !result.username.isEmpty else { return nil }
        return result
    }

    var missing: String? {
        if address == nil { return mode == .fullURL ? "Enter the wall's sign-in URL." : "Enter a host and a port." }
        if profile.username.trimmingCharacters(in: .whitespaces).isEmpty { return "Enter the username." }
        return nil
    }

    var loginURLPreview: String? {
        guard let address else { return nil }
        if mode == .fullURL { return normalizedFullURL }
        var preview = WallProfile()
        preview.host = address.host
        preview.port = address.port
        return preview.loginURL
    }
}

// MARK: - Window content

struct SettingsView: View {
    @ObservedObject var manager: WallManager

    enum Tab: Hashable { case walls, general, activity }
    @State private var tab: Tab

    init(manager: WallManager, initialTab: Tab = .walls) {
        self.manager = manager
        _tab = State(initialValue: initialTab)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Group {
                switch tab {
                case .walls: WallsTab(manager: manager)
                case .general: GeneralTab(manager: manager)
                case .activity: ActivityTab(manager: manager)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: 820, height: 620)
        .background(BX.bg)
        .onChange(of: manager.settingsSelection) { _, id in
            if id != nil { tab = .walls }
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            BublexWallMark(size: 38)
            VStack(alignment: .leading, spacing: 1) {
                Text("Bublex Wall")
                    .font(BX.display(19, .bold))
                    .foregroundStyle(BX.ink)
                Text("Keeps your firewall sign-ins open")
                    .font(.system(size: 11.5))
                    .foregroundStyle(BX.mute)
            }
            Spacer()
            ChipPicker(options: [(Tab.walls, "Walls"), (Tab.general, "General"), (Tab.activity, "Activity")],
                       selection: $tab)
        }
        .padding(.horizontal, 20)
        .padding(.top, 14)
        .padding(.bottom, 12)
    }
}

// MARK: - Walls

private struct WallsTab: View {
    @ObservedObject var manager: WallManager

    @State private var draft: WallDraft?
    @State private var baseline: WallDraft?
    @State private var confirmDelete = false
    @State private var showPassword = false
    @State private var showAdvanced = false
    @State private var testing = false
    @State private var testResult: TestResult?
    @State private var savedFlash = false
    @FocusState private var passwordFocused: Bool

    private struct TestResult: Equatable {
        let ok: Bool
        let text: String
    }

    private var selection: UUID? { draft?.profile.id }
    private var isDirty: Bool { draft != baseline }

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            sidebar
            if draft != nil {
                editor
            } else {
                placeholder
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 18)
        .onAppear {
            if draft == nil { select(manager.settingsSelection ?? manager.attentionWallID ?? manager.profiles.first?.id) }
        }
        .onChange(of: manager.settingsSelection) { _, id in
            if let id { select(id) }
        }
        // Switching tab or closing the window keeps complete edits.
        .onDisappear { commitIfDirty() }
        .alert("Remove \"\(draft?.profile.displayName ?? "this wall")\"?", isPresented: $confirmDelete) {
            Button("Remove", role: .destructive) { removeSelected() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The wall and its saved password are deleted from this Mac. This cannot be undone.")
        }
    }

    // MARK: Sidebar

    private var sidebar: some View {
        VStack(spacing: 8) {
            ScrollView {
                VStack(spacing: 4) {
                    ForEach(manager.profiles) { profile in
                        SidebarRow(title: profile.displayName, subtitle: profile.address,
                                   status: manager.state(for: profile.id).status,
                                   selected: selection == profile.id) { select(profile.id) }
                    }
                    if let draft, draft.isNew {
                        SidebarRow(title: draft.profile.displayName, subtitle: "Not saved yet",
                                   status: .paused, selected: true) {}
                    }
                }
                .padding(6)
            }
            .scrollIndicators(.never)

            HStack(spacing: 6) {
                Button {
                    startNew()
                } label: {
                    Label("Add", systemImage: "plus")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(BX.accInk)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(BX.acc2))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help("Add a wall")

                Spacer(minLength: 0)

                IconBubbleButton(systemImage: "plus.square.on.square", help: "Duplicate this wall") {
                    guard let id = selection, manager.profile(id) != nil else { return }
                    commitIfDirty()
                    if let copy = manager.duplicate(id) { load(copy) }
                }
                .disabled(draft == nil || draft?.isNew == true)
                IconBubbleButton(systemImage: "trash", help: "Remove this wall", tint: BX.peachInk) {
                    if draft?.isNew == true { removeSelected() } else { confirmDelete = true }
                }
                .disabled(draft == nil)
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 8)
        }
        .frame(width: 232)
        .frame(maxHeight: .infinity)
        .bxCard(padding: 0)
    }

    private var placeholder: some View {
        ZStack {
            FlowingBubbles(count: 14)
            VStack(spacing: 10) {
                BublexWallMark(size: 64)
                Text("No walls yet")
                    .font(BX.display(18))
                    .foregroundStyle(BX.ink)
                Text("A wall is a firewall that wants you to sign in on a web page before it lets traffic through. Add one and Bublex Wall keeps it open.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(BX.ink2)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 340)
                Button("Add a wall") { startNew() }
                    .buttonStyle(BXButtonStyle(kind: .primary))
                    .padding(.top, 4)
            }
            .padding(24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .bxCard(padding: 0)
        .clipShape(RoundedRectangle(cornerRadius: BX.radius, style: .continuous))
    }

    // MARK: Editor

    private var editor: some View {
        VStack(spacing: 10) {
            ScrollView {
                VStack(spacing: 10) {
                    if let id = selection, manager.state(for: id).status == .needsPassword {
                        Banner(tone: .peach, symbol: "key.fill",
                               text: manager.state(for: id).detail ?? "The password was not accepted.",
                               note: "Enter the password and save. Bublex Wall never retries a refused password on its own, so repeated attempts cannot lock the account.")
                    }
                    identityCard
                    addressCard
                    signInCard
                    keepOpenCard
                    advancedCard
                }
                .padding(.bottom, 2)
            }
            .scrollIndicators(.never)
            actionBar
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var identityCard: some View {
        SettingsCard(title: "Wall") {
            FormRow("Name") {
                BXField(placeholder: "e.g. IBM firewall", text: bind(\.profile.name))
            }
            FormRow("Keep open") {
                Toggle("", isOn: bind(\.profile.isEnabled))
                    .toggleStyle(BXToggleStyle())
                    .labelsHidden()
                    .accessibilityLabel("Keep this wall signed in")
                Text(draft?.profile.isEnabled == true ? "Signed in and checked in the background" : "Paused: no sign-in, no checks")
                    .font(.system(size: 11.5))
                    .foregroundStyle(BX.mute)
                Spacer(minLength: 0)
            }
        }
    }

    private var addressCard: some View {
        SettingsCard(title: "Address") {
            FormRow("Enter as") {
                ChipPicker(options: [(WallDraft.EntryMode.hostPort, "Host & port"), (WallDraft.EntryMode.fullURL, "Full URL")],
                           selection: Binding(get: { draft?.mode ?? .hostPort }, set: switchMode))
                Spacer(minLength: 0)
            }
            if draft?.mode == .fullURL {
                FormRow("Sign-in URL") {
                    BXField(placeholder: "https://firewall.example.com:6082/php/uid.php?vsys=1&rule=0",
                            text: bind(\.fullURL), monospaced: true)
                }
            } else {
                FormRow("Host") {
                    BXField(placeholder: "firewall.example.com", text: bind(\.profile.host), monospaced: true)
                    Text("Port").font(.system(size: 12)).foregroundStyle(BX.mute)
                    BXField(placeholder: "443", text: bind(\.profile.port), monospaced: true)
                        .frame(width: 74)
                }
            }
            if draft?.loginURLPreview?.lowercased().hasPrefix("http://") == true {
                Text("This address is plain http: the password would travel unencrypted.")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(BX.peachInk)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, FormRow<EmptyView>.labelWidth + 10)
            }
            FormRow("Signs in at") {
                Text(draft?.loginURLPreview ?? "Enter an address to see where the sign-in goes.")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(draft?.loginURLPreview == nil ? BX.peachInk : BX.ink2)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
        }
    }

    private var signInCard: some View {
        SettingsCard(title: "Sign-in") {
            FormRow("Username") {
                BXField(placeholder: "Username", text: bind(\.profile.username))
            }
            FormRow("Password") {
                Group {
                    if showPassword {
                        TextField("Password", text: bind(\.password))
                    } else {
                        SecureField("Password", text: bind(\.password))
                    }
                }
                .focused($passwordFocused)
                .bxFieldChrome(focused: passwordFocused)
                IconBubbleButton(systemImage: showPassword ? "eye.slash" : "eye",
                                 help: showPassword ? "Hide password" : "Show password") { showPassword.toggle() }
            }
            Text("The password is stored in the macOS Keychain, never in a file.")
                .font(.system(size: 11))
                .foregroundStyle(BX.mute)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, FormRow<EmptyView>.labelWidth + 10)
        }
    }

    private var keepOpenCard: some View {
        SettingsCard(title: "Keeping it open") {
            FormRow("Sign in again") {
                ChipPicker(options: [(0, "Off"), (5, "5"), (10, "10"), (15, "15"), (30, "30"), (60, "60 min")],
                           selection: bind(\.profile.refreshMinutes))
                Spacer(minLength: 0)
            }
            FormRow("Check target") {
                BXField(placeholder: "Optional: host:port or URL that only works behind this wall",
                        text: bind(\.profile.probeTarget), monospaced: true)
            }
            Text("Firewalls drop a sign-in after sleep, a VPN reconnect or a quiet hour without saying so. Bublex Wall signs in again on a timer and whenever the Mac wakes, unlocks or changes network. With a check target it also notices a closed wall within a minute and reopens it.")
                .font(.system(size: 11))
                .foregroundStyle(BX.mute)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, FormRow<EmptyView>.labelWidth + 10)
            FormRow("Certificate") {
                Toggle("", isOn: bind(\.profile.trustSelfSigned))
                    .toggleStyle(BXToggleStyle())
                    .labelsHidden()
                    .accessibilityLabel("Trust this wall's self-signed certificate")
                Text("Trust this wall's self-signed certificate")
                    .font(.system(size: 11.5))
                    .foregroundStyle(BX.mute)
                Spacer(minLength: 0)
            }
        }
    }

    private var advancedCard: some View {
        SettingsCard(title: "Other portals", collapsed: !showAdvanced, toggle: { showAdvanced.toggle() }) {
            Text("The defaults fit a Palo Alto authentication portal. For another kind of sign-in page, describe its form here.")
                .font(.system(size: 11))
                .foregroundStyle(BX.mute)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            FormRow("Form body") {
                BXField(placeholder: WallProfile.defaultBodyTemplate, text: bind(\.profile.bodyTemplate), monospaced: true)
                IconBubbleButton(systemImage: "arrow.uturn.backward", help: "Back to the Palo Alto default") {
                    draft?.profile.bodyTemplate = WallProfile.defaultBodyTemplate
                }
            }
            Text("{user}, {escapedUser} and {password} are replaced when signing in.")
                .font(.system(size: 11))
                .foregroundStyle(BX.mute)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, FormRow<EmptyView>.labelWidth + 10)
            FormRow("Success text") {
                BXField(placeholder: "Optional: text the answer must contain", text: bind(\.profile.successMarker))
            }
            FormRow("Failure text") {
                BXField(placeholder: "Optional: text that means \"refused\"", text: bind(\.profile.failureMarker))
            }
        }
    }

    private var actionBar: some View {
        HStack(spacing: 8) {
            Button {
                runTest()
            } label: {
                HStack(spacing: 6) {
                    if testing { BubbleDots(color: BX.ink2, dot: 3) }
                    Text(testing ? "Testing" : "Test")
                }
            }
            .buttonStyle(BXButtonStyle(kind: .soft))
            .disabled(testing || draft?.address == nil)
            .help("Check that the portal and the check target answer. Does not sign in.")

            if let testResult {
                Pill(text: testResult.text, tone: testResult.ok ? .mint : .peach)
                    .transition(.opacity.combined(with: .scale(scale: 0.9)))
            } else if let missing = draft?.missing {
                Text(missing).font(.system(size: 11.5)).foregroundStyle(BX.mute)
            } else if savedFlash {
                Pill(text: "Saved", tone: .mint).transition(.opacity)
            }
            Spacer(minLength: 0)
            if isDirty, draft?.isNew != true {
                Button("Revert") { draft = baseline; testResult = nil }
                    .buttonStyle(BXButtonStyle(kind: .soft))
            }
            Button(draft?.profile.isEnabled == true ? "Save & sign in" : "Save") { commit(flash: true) }
                .buttonStyle(BXButtonStyle(kind: .primary))
                .keyboardShortcut(.defaultAction)
                .disabled(draft?.resolved == nil || (!isDirty && draft?.isNew != true && !needsRetry))
        }
        .animation(.easeOut(duration: 0.2), value: testResult)
        .animation(.easeOut(duration: 0.2), value: savedFlash)
    }

    /// A refused wall can be retried with unchanged values (the server side may have
    /// been the problem), so Save stays available for it.
    private var needsRetry: Bool {
        guard let id = selection else { return false }
        let status = manager.state(for: id).status
        return status == .needsPassword || status == .failed
    }

    // MARK: Actions

    /// Read through a fallback: SwiftUI may still ask a binding for its value in the
    /// same update that removes the editor.
    private static let emptyDraft = WallDraft(profile: WallProfile(), password: "", isNew: true)

    private func bind<T>(_ keyPath: WritableKeyPath<WallDraft, T>) -> Binding<T> {
        Binding(get: { (draft ?? Self.emptyDraft)[keyPath: keyPath] },
                set: { draft?[keyPath: keyPath] = $0; testResult = nil })
    }

    /// The two entry modes edit different fields; carry the address across so a
    /// switch never shows stale text.
    private func switchMode(_ mode: WallDraft.EntryMode) {
        guard var current = draft, current.mode != mode else { return }
        switch mode {
        case .fullURL:
            if let address = current.address {
                var preview = WallProfile()
                preview.host = address.host
                preview.port = address.port
                current.fullURL = preview.loginURL
            }
        case .hostPort:
            if let parsed = WallProfile.parseAddress(current.fullURL) {
                current.profile.host = parsed.host
                current.profile.port = parsed.port
            }
        }
        current.mode = mode
        draft = current
        testResult = nil
    }

    private func select(_ id: UUID?) {
        guard id != selection else { focusPasswordIfRefused(); return }
        commitIfDirty()
        if let id { load(id) } else { draft = nil; baseline = nil }
    }

    private func load(_ id: UUID) {
        guard let profile = manager.profile(id) else { draft = nil; baseline = nil; return }
        let refused = manager.state(for: id).status == .needsPassword
        let saved = WallDraft(profile: profile, password: manager.password(for: id), isNew: false)
        baseline = saved
        draft = saved
        // A refused password is cleared so it is typed again, not re-sent unchanged.
        if refused { draft?.password = "" }
        testResult = nil
        showPassword = false
        manager.settingsSelection = id
        focusPasswordIfRefused()
    }

    private func focusPasswordIfRefused() {
        guard let id = selection, manager.state(for: id).status == .needsPassword else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { passwordFocused = true }
    }

    private func startNew() {
        commitIfDirty()
        var profile = WallProfile()
        profile.port = WallProfile.defaultPortalPort
        draft = WallDraft(profile: profile, password: "", isNew: true)
        baseline = nil
        testResult = nil
        showPassword = false
    }

    /// Leaving a wall with complete, changed values saves them; incomplete ones are dropped.
    private func commitIfDirty() {
        guard isDirty, draft?.resolved != nil, draft?.isNew != true else { return }
        commit(flash: false)
    }

    private func commit(flash: Bool) {
        guard var current = draft, let profile = current.resolved else { return }
        manager.save(profile, password: current.password)
        current = WallDraft(profile: profile, password: current.password, isNew: false)
        draft = current
        baseline = current
        manager.settingsSelection = profile.id
        guard flash else { return }
        savedFlash = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) { savedFlash = false }
    }

    private func removeSelected() {
        guard let current = draft else { return }
        if !current.isNew { manager.delete(current.profile.id) }
        draft = nil
        baseline = nil
        manager.settingsSelection = nil
        if let next = manager.profiles.first?.id { load(next) }
    }

    private func runTest() {
        guard let current = draft, let address = current.address else { return }
        testing = true
        testResult = nil
        let probeTarget = current.profile.probeTarget.trimmingCharacters(in: .whitespaces)
        let trust = current.profile.trustSelfSigned
        Task {
            let latency = await PortalClient.tcpCheck(host: address.host, port: address.port)
            var result: TestResult
            if let latency {
                result = TestResult(ok: true, text: "Portal answers in \(latency) ms")
                if !probeTarget.isEmpty {
                    switch await PortalClient.probe(target: probeTarget, portalHost: address.host, trustSelfSigned: trust) {
                    case .ok(let ms): result = TestResult(ok: true, text: "Portal \(latency) ms · target \(ms) ms")
                    case .blocked: result = TestResult(ok: false, text: "Portal answers, check target does not")
                    }
                }
            } else {
                result = TestResult(ok: false, text: "Portal does not answer on this network")
            }
            testing = false
            testResult = result
        }
    }
}

private struct SidebarRow: View {
    let title: String
    let subtitle: String
    let status: WallStatus
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                StatusBubble(status: status, size: 24)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(BX.display(12.5))
                        .foregroundStyle(BX.ink)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.system(size: 10.5))
                        .foregroundStyle(BX.mute)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(selected ? BX.acc2 : (hovering ? BX.soft : .clear)))
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: - General

private struct GeneralTab: View {
    @ObservedObject var manager: WallManager

    @State private var includePasswords = false
    @State private var exportPassphrase = ""
    @State private var exportDocument: ArchiveDocument?
    @State private var showExporter = false
    @State private var showImporter = false
    @State private var pendingImport: Data?
    @State private var importPassphrase = ""
    @State private var message: (ok: Bool, text: String)?

    private func aboutLink(_ title: String, _ url: String) -> some View {
        Group {
            if let destination = URL(string: url) {
                Link(title, destination: destination)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(BX.acc)
            }
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                SettingsCard(title: "Behaviour") {
                    ToggleRow(title: "Open at login",
                              note: "Start Bublex Wall when you log in to this Mac.",
                              isOn: Binding(get: { manager.launchAtLogin }, set: { manager.setLaunchAtLogin($0) }))
                    if let error = manager.launchAtLoginError {
                        Text(error).font(.system(size: 11)).foregroundStyle(BX.peachInk)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    ToggleRow(title: "Reconnect on its own",
                              note: "Keep trying when a wall is out of reach: after 5 s, then slower, up to every 5 minutes. A refused password is never retried.",
                              isOn: $manager.autoReconnect)
                    ToggleRow(title: "Notifications",
                              note: "Tell me when a wall stays closed, opens again or needs its password.",
                              isOn: $manager.notificationsEnabled)
                }

                SettingsCard(title: "Move your walls") {
                    Text("Export writes all walls to one file you can import on another Mac. Passwords stay out unless you add them, and then they are encrypted with a passphrase of your choice.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(BX.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    ToggleRow(title: "Include passwords", note: nil, isOn: $includePasswords)
                    if includePasswords {
                        FormRow("Passphrase") {
                            SecureFieldRow(placeholder: "At least 8 characters", text: $exportPassphrase)
                        }
                    }
                    HStack(spacing: 8) {
                        Button("Export walls…") { startExport() }
                            .buttonStyle(BXButtonStyle(kind: .primary))
                            .disabled(manager.profiles.isEmpty || (includePasswords && exportPassphrase.count < 8))
                        Button("Import walls…") { showImporter = true }
                            .buttonStyle(BXButtonStyle(kind: .soft))
                        if let message {
                            Text(message.text)
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(message.ok ? BX.mintInk : BX.peachInk)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.top, 2)
                }

                SettingsCard(title: "About") {
                    HStack(alignment: .top, spacing: 12) {
                        BublexWallMark(size: 44)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Bublex Wall")
                                .font(BX.display(14))
                                .foregroundStyle(BX.ink)
                            Text("Version \(AppInfo.version) (build \(AppInfo.build))")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(BX.ink2)
                            Text("By Alexander Seelert")
                                .font(.system(size: 11.5))
                                .foregroundStyle(BX.ink2)
                            Text("Signs in to firewall web portals and keeps the sign-ins alive. It is not a VPN: it changes no routes and carries no traffic.")
                                .font(.system(size: 11.5))
                                .foregroundStyle(BX.mute)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.top, 2)
                            HStack(spacing: 14) {
                                aboutLink("Release notes", AppInfo.releaseURL)
                                aboutLink("All releases", AppInfo.releasesURL)
                                aboutLink("Source code", AppInfo.repoURL)
                            }
                            .padding(.top, 4)
                        }
                        Spacer(minLength: 0)
                    }
                    if let error = manager.keychainError {
                        Text(error).font(.system(size: 11)).foregroundStyle(BX.peachInk)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 18)
        }
        .scrollIndicators(.never)
        .fileExporter(isPresented: $showExporter, document: exportDocument, contentType: .json,
                      defaultFilename: "Bublex Walls") { result in
            switch result {
            case .success: message = (true, includePasswords ? "Exported with encrypted passwords." : "Exported without passwords.")
            case .failure(let error): message = (false, error.localizedDescription)
            }
            exportDocument = nil
            exportPassphrase = ""
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.json]) { result in
            switch result {
            case .success(let url): readImport(url)
            case .failure(let error): message = (false, error.localizedDescription)
            }
        }
        .alert("This export contains passwords", isPresented: Binding(get: { pendingImport != nil },
                                                                     set: { if !$0 { pendingImport = nil; importPassphrase = "" } })) {
            SecureField("Passphrase", text: $importPassphrase)
            Button("Import") { finishImport(passphrase: importPassphrase) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Enter the passphrase that was chosen when the file was exported.")
        }
    }

    private func startExport() {
        do {
            let data = try manager.exportArchive(passphrase: includePasswords ? exportPassphrase : nil)
            exportDocument = ArchiveDocument(data: data)
            showExporter = true
        } catch {
            message = (false, error.localizedDescription)
        }
    }

    private func readImport(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else {
            message = (false, "The file could not be read.")
            return
        }
        do {
            message = (true, try manager.importArchive(data, passphrase: nil).text)
        } catch WallArchive.ArchiveError.passphraseNeeded {
            importPassphrase = ""
            pendingImport = data
        } catch {
            message = (false, error.localizedDescription)
        }
    }

    private func finishImport(passphrase: String) {
        guard let data = pendingImport else { return }
        do {
            message = (true, try manager.importArchive(data, passphrase: passphrase).text)
        } catch {
            message = (false, error.localizedDescription)
        }
        pendingImport = nil
        importPassphrase = ""
    }
}

struct ArchiveDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

// MARK: - Activity

private struct ActivityTab: View {
    @ObservedObject var manager: WallManager
    @State private var copied = false

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                Text("What happened, newest first. Kept until you quit.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(BX.mute)
                Spacer()
                Button(copied ? "Copied" : "Copy diagnostics") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(manager.diagnosticsSummary(), forType: .string)
                    copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { copied = false }
                }
                .buttonStyle(BXButtonStyle(kind: .soft, compact: true))
                .help("Copies the state of every wall and the recent activity. Never contains a password.")
                Button("Clear") { manager.clearActivity() }
                    .buttonStyle(BXButtonStyle(kind: .soft, compact: true))
                    .disabled(manager.activity.isEmpty)
            }
            if manager.activity.isEmpty {
                ZStack {
                    FlowingBubbles(count: 12)
                    Text("Nothing has happened yet.")
                        .font(BX.display(14))
                        .foregroundStyle(BX.ink2)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .bxCard(padding: 0)
                .clipShape(RoundedRectangle(cornerRadius: BX.radius, style: .continuous))
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(manager.activity) { entry in
                            HStack(alignment: .top, spacing: 10) {
                                Circle()
                                    .fill(entry.kind == .good ? BX.mintInk : (entry.kind == .bad ? BX.peachInk : BX.mute))
                                    .frame(width: 7, height: 7)
                                    .padding(.top, 5)
                                Text(entry.date.formatted(date: .omitted, time: .standard))
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .foregroundStyle(BX.mute)
                                    .frame(width: 72, alignment: .leading)
                                Text(entry.wall)
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(BX.ink)
                                    .lineLimit(1)
                                    .frame(width: 130, alignment: .leading)
                                Text(entry.text)
                                    .font(.system(size: 12))
                                    .foregroundStyle(BX.ink2)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            Divider().overlay(BX.line).padding(.leading, 14)
                        }
                    }
                    .padding(.vertical, 6)
                }
                .scrollIndicators(.never)
                .bxCard(padding: 0)
                .clipShape(RoundedRectangle(cornerRadius: BX.radius, style: .continuous))
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 18)
    }
}

// MARK: - Building blocks

private struct SettingsCard<Content: View>: View {
    let title: String
    var collapsed = false
    var toggle: (() -> Void)?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            if let toggle {
                Button(action: toggle) {
                    HStack(spacing: 6) {
                        Text(title).font(BX.display(13)).foregroundStyle(BX.ink)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(BX.mute)
                            .rotationEffect(.degrees(collapsed ? 0 : 90))
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else {
                Text(title).font(BX.display(13)).foregroundStyle(BX.ink)
            }
            if !collapsed { content }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .bxCard(padding: 14)
        .animation(.easeOut(duration: 0.18), value: collapsed)
    }
}

private struct FormRow<Content: View>: View {
    static var labelWidth: CGFloat { 92 }
    let label: String
    @ViewBuilder let content: Content

    init(_ label: String, @ViewBuilder content: () -> Content) {
        self.label = label
        self.content = content()
    }

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Text(label)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(BX.ink2)
                .frame(width: Self.labelWidth, alignment: .leading)
            content
        }
    }
}

private struct ToggleRow: View {
    let title: String
    let note: String?
    @Binding var isOn: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 12.5, weight: .medium)).foregroundStyle(BX.ink)
                if let note {
                    Text(note).font(.system(size: 11)).foregroundStyle(BX.mute)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            Toggle("", isOn: $isOn)
                .toggleStyle(BXToggleStyle())
                .labelsHidden()
                .accessibilityLabel(title)
        }
    }
}

private struct SecureFieldRow: View {
    let placeholder: String
    @Binding var text: String
    @FocusState private var focused: Bool

    var body: some View {
        SecureField(placeholder, text: $text)
            .focused($focused)
            .bxFieldChrome(focused: focused)
    }
}

private struct Banner: View {
    let tone: Tone
    let symbol: String
    let text: String
    let note: String

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(tone.ink)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 3) {
                Text(text).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(tone.ink)
                Text(note).font(.system(size: 11.5)).foregroundStyle(tone.ink.opacity(0.85))
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(tone.fill))
    }
}
