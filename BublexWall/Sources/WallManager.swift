import Foundation
import Network
import AppKit
import ServiceManagement
import UserNotifications

/// Keeps every enabled wall signed in, in parallel, and keeps the shown status honest.
///
/// "Signed in" used to be set once and then trusted. It went stale whenever the
/// firewall dropped the session without the app noticing: after sleep, after a VPN
/// reconnect, after the screen had been locked for a while. So the state of each wall
/// is now re-established, not assumed, on every one of these:
///   - the Mac or its display wakes, the screen is unlocked, the session comes back
///   - the network path changes (Wi-Fi, Ethernet, a VPN interface coming or going)
///   - a wall-clock gap between two ticks (a sleep nobody told us about)
///   - a timer: a light check every minute, a full sign-in every `refreshMinutes`
@MainActor
final class WallManager: ObservableObject {
    @Published private(set) var profiles: [WallProfile] = []
    @Published private(set) var states: [UUID: WallState] = [:]
    @Published private(set) var activity: [ActivityEntry] = []
    @Published private(set) var networkAvailable = true
    /// Set when a wall's password is refused; the app opens Settings on that wall.
    @Published var attentionWallID: UUID?
    /// The wall Settings should show.
    @Published var settingsSelection: UUID?
    @Published private(set) var launchAtLogin = false
    @Published var launchAtLoginError: String?

    @Published var autoReconnect: Bool {
        didSet { if !isPreview { defaults.set(autoReconnect, forKey: Keys.autoReconnect) } }
    }
    @Published var notificationsEnabled: Bool {
        didSet {
            guard !isPreview else { return }
            defaults.set(notificationsEnabled, forKey: Keys.notifications)
            if notificationsEnabled {
                UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
            }
        }
    }

    let isPreview: Bool
    private let store: ProfileStore
    private let defaults = UserDefaults.standard

    private enum Keys {
        static let autoReconnect = "autoReconnect"
        static let notifications = "notifications"
    }

    private var tasks: [UUID: Task<Void, Never>] = [:]
    /// Identifies the newest run per wall; a superseded run must not write its result.
    private var runTokens: [UUID: UUID] = [:]
    private var ticker: Timer?
    private var lastTick = Date()
    private var pathMonitor: NWPathMonitor?
    private var pathSignature: String?
    private var pendingRevalidation: Task<Void, Never>?
    private var pendingForce = false
    private var observers: [NSObjectProtocol] = []
    private var distributedObservers: [DistributedObserver] = []
    private var activityToken: NSObjectProtocol?
    /// Last settled health per wall, so the activity log records changes, not repeats.
    private var settledUp: [UUID: Bool] = [:]
    /// Walls whose drop was announced; they get an "open again" when they recover.
    private var announcedDown: Set<UUID> = []

    private static let tickInterval: TimeInterval = 15
    private static let verifyInterval: TimeInterval = 60
    private static let stuckAfter: TimeInterval = 75
    private static let backoff: [TimeInterval] = [5, 10, 20, 40, 80, 160, 300]

    init(preview: Bool = false) {
        isPreview = preview
        store = ProfileStore(inMemory: preview)
        autoReconnect = UserDefaults.standard.object(forKey: Keys.autoReconnect) as? Bool ?? true
        notificationsEnabled = UserDefaults.standard.object(forKey: Keys.notifications) as? Bool ?? false
        guard !preview else { return }

        profiles = store.loadProfiles()
        if profiles.isEmpty, let migrated = store.migrateLegacyIfNeeded() {
            profiles = [migrated]
            store.saveProfiles(profiles)
            log(migrated, "Carried over from IBMAS Firefighter Wall", .info)
        }
        for profile in profiles {
            states[profile.id] = WallState(status: profile.isEnabled ? .connecting : .paused)
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled

        // A menu bar app with no window is a prime App Nap candidate, and napped
        // timers fire minutes late. The checks below are the whole point of the app.
        activityToken = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiatedAllowingIdleSystemSleep],
            reason: "Keeping firewall sign-ins alive")

        startSystemObservers()
        startPathMonitor()
        startTicker()
        connectAll(reason: "Starting up")
    }

    // MARK: - Lookup

    func profile(_ id: UUID) -> WallProfile? { profiles.first { $0.id == id } }
    func state(for id: UUID) -> WallState { states[id] ?? WallState() }
    func password(for id: UUID) -> String { store.password(for: id) ?? "" }
    var keychainError: String? { store.lastKeychainError }

    var summary: WallSummary {
        let enabled = profiles.filter(\.isEnabled)
        guard !enabled.isEmpty else { return .empty }
        let statuses = enabled.map { state(for: $0.id).status }
        if statuses.contains(.needsPassword) { return .attention }
        if statuses.contains(.connecting) { return .working }
        let up = statuses.filter { $0 == .connected }.count
        if up == statuses.count { return .allUp }
        return up == 0 ? .down : .partial(up: up, of: statuses.count)
    }

    // MARK: - Editing walls

    /// Adds or replaces a wall. `password` nil keeps the saved one.
    func save(_ profile: WallProfile, password: String?) {
        if let password { store.setPassword(password, for: profile.id) }
        if let index = profiles.firstIndex(where: { $0.id == profile.id }) {
            profiles[index] = profile
        } else {
            profiles.append(profile)
        }
        store.saveProfiles(profiles)
        if profile.isEnabled {
            connect(profile.id, reason: "Settings saved")
        } else {
            pause(profile.id)
        }
    }

    func delete(_ id: UUID) {
        cancelRun(id)
        if let profile = profile(id) { log(profile, "Removed", .info) }
        profiles.removeAll { $0.id == id }
        states[id] = nil
        settledUp[id] = nil
        announcedDown.remove(id)
        store.removePassword(for: id)
        store.saveProfiles(profiles)
        if attentionWallID == id { attentionWallID = nil }
    }

    /// Copies a wall, password included. The copy starts paused so it does not sign
    /// in to the same address twice before its URL has been changed.
    @discardableResult
    func duplicate(_ id: UUID) -> UUID? {
        guard var copy = profile(id) else { return nil }
        let password = store.password(for: id)
        copy.id = UUID()
        copy.name = "\(copy.displayName) copy"
        copy.isEnabled = false
        profiles.append(copy)
        store.saveProfiles(profiles)
        if let password { store.setPassword(password, for: copy.id) }
        states[copy.id] = WallState(status: .paused)
        return copy.id
    }

    func setEnabled(_ id: UUID, _ enabled: Bool) {
        guard let index = profiles.firstIndex(where: { $0.id == id }), profiles[index].isEnabled != enabled else { return }
        profiles[index].isEnabled = enabled
        store.saveProfiles(profiles)
        if enabled { connect(id, reason: "Turned on") } else { pause(id) }
    }

    private func pause(_ id: UUID) {
        cancelRun(id)
        states[id] = WallState(status: .paused)
        settledUp[id] = nil
        if attentionWallID == id { attentionWallID = nil }
        if let profile = profile(id) { log(profile, "Paused", .info) }
    }

    // MARK: - Connecting

    func connectAll(reason: String) {
        for profile in profiles where profile.isEnabled { connect(profile.id, reason: reason) }
    }

    /// Starts a full sign-in for one wall, replacing whatever was running for it.
    func connect(_ id: UUID, reason: String) {
        guard let profile = profile(id), profile.isEnabled else { return }
        tasks[id]?.cancel()
        if isPreview {
            // Demo mode: act the sign-in out without touching the network.
            mutate(id) { $0.status = .connecting; $0.detail = reason; $0.nextRetry = nil }
            tasks[id] = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 1_600_000_000)
                guard let self, !Task.isCancelled else { return }
                self.mutate(id) { $0 = WallState(status: .connected, lastSignIn: Date(), lastVerified: Date()) }
                self.tasks[id] = nil
            }
            return
        }
        let token = UUID()
        runTokens[id] = token
        mutate(id) {
            $0.status = .connecting
            $0.detail = reason
            $0.startedAt = Date()
            $0.nextRetry = nil
        }
        tasks[id] = Task { [weak self] in
            await self?.signIn(profile, token: token)
        }
    }

    private func cancelRun(_ id: UUID) {
        tasks[id]?.cancel()
        tasks[id] = nil
        runTokens[id] = nil
    }

    private func isCurrent(_ id: UUID, _ token: UUID) -> Bool {
        runTokens[id] == token && !Task.isCancelled
    }

    private func signIn(_ profile: WallProfile, token: UUID) async {
        let id = profile.id
        defer { if runTokens[id] == token { tasks[id] = nil } }

        guard let password = store.password(for: id), !password.isEmpty else {
            needsPassword(profile, store.lastKeychainError ?? "No password is saved for this wall.")
            return
        }
        guard !profile.host.isEmpty, NWEndpoint.Port(profile.port) != nil else {
            stop(profile, "\"\(profile.address)\" is not a valid address.")
            return
        }

        let latency = await PortalClient.tcpCheck(host: profile.host, port: profile.port)
        guard isCurrent(id, token) else { return }
        guard let latency else {
            fail(profile, .unreachable, "The portal cannot be reached on this network.")
            return
        }

        do {
            let outcome = try await PortalClient.signIn(profile: profile, password: password)
            guard isCurrent(id, token) else { return }
            switch outcome {
            case .accepted:
                mutate(id) { $0.lastSignIn = Date(); $0.latencyMs = latency }
                if !profile.probeTarget.trimmingCharacters(in: .whitespaces).isEmpty {
                    let probe = await PortalClient.probe(target: profile.probeTarget, portalHost: profile.host,
                                                         trustSelfSigned: profile.trustSelfSigned)
                    guard isCurrent(id, token) else { return }
                    if case .blocked(let why) = probe {
                        fail(profile, .blocked, "Signed in, but \(profile.probeTarget) \(why).")
                        return
                    }
                }
                succeed(profile)
            case .rejected(let message):
                needsPassword(profile, message)
            case .challenge(let message):
                let hint = message.isEmpty ? "" : " (\(message))"
                stop(profile, "The portal asks for an extra sign-in step\(hint). Open it in your browser once.")
            case .serverError(let code):
                fail(profile, .failed, "The portal answered with an error (HTTP \(code)).")
            }
        } catch {
            guard isCurrent(id, token) else { return }
            fail(profile, .failed, PortalClient.describe(error))
        }
    }

    /// The cheap check between sign-ins: is the portal still there, and does the
    /// check target still answer? Either failing leads to a full sign-in.
    private func verify(_ id: UUID) {
        guard !isPreview, tasks[id] == nil, let profile = profile(id), profile.isEnabled else { return }
        let token = UUID()
        runTokens[id] = token
        tasks[id] = Task { [weak self] in
            guard let self else { return }
            defer { if self.runTokens[id] == token { self.tasks[id] = nil } }
            let latency = await PortalClient.tcpCheck(host: profile.host, port: profile.port)
            guard self.isCurrent(id, token) else { return }
            guard let latency else {
                self.connect(id, reason: "The portal stopped answering")
                return
            }
            if !profile.probeTarget.trimmingCharacters(in: .whitespaces).isEmpty {
                let probe = await PortalClient.probe(target: profile.probeTarget, portalHost: profile.host,
                                                     trustSelfSigned: profile.trustSelfSigned)
                guard self.isCurrent(id, token) else { return }
                if case .blocked = probe {
                    self.log(profile, "Check target stopped answering, signing in again", .bad)
                    self.connect(id, reason: "The wall closed, signing in again")
                    return
                }
            }
            self.mutate(id) { $0.lastVerified = Date(); $0.latencyMs = latency }
        }
    }

    // MARK: - Outcomes

    private func succeed(_ profile: WallProfile) {
        let wasUp = settledUp[profile.id]
        mutate(profile.id) {
            $0.status = .connected
            $0.detail = nil
            $0.lastSignIn = Date()
            $0.lastVerified = Date()
            $0.attempts = 0
            $0.nextRetry = nil
            $0.startedAt = nil
        }
        if attentionWallID == profile.id { attentionWallID = nil }
        if wasUp != true { log(profile, "Signed in", .good) }
        if announcedDown.remove(profile.id) != nil {
            notify("\(profile.displayName) is open again", "Signed in to \(profile.address).")
        }
        settledUp[profile.id] = true
    }

    /// A failure worth retrying: backs off 5 s … 5 min and then keeps trying at that
    /// pace for as long as auto-reconnect is on.
    private func fail(_ profile: WallProfile, _ status: WallStatus, _ message: String) {
        let wasUp = settledUp[profile.id]
        var attempts = 0
        mutate(profile.id) {
            $0.attempts += 1
            attempts = $0.attempts
            $0.status = status
            $0.detail = message
            $0.startedAt = nil
            let delay = Self.backoff[min($0.attempts - 1, Self.backoff.count - 1)]
            $0.nextRetry = autoReconnect ? Date().addingTimeInterval(delay) : nil
        }
        if wasUp != false || attempts == 1 { log(profile, message, .bad) }
        // Right after a wake the first tries fail because the network is not back
        // yet. Only a wall that stays down is worth a notification.
        if attempts == 3, !announcedDown.contains(profile.id) {
            announcedDown.insert(profile.id)
            notify("\(profile.displayName) closed", message)
        }
        settledUp[profile.id] = false
    }

    /// A failure retrying cannot fix.
    private func stop(_ profile: WallProfile, _ message: String) {
        mutate(profile.id) {
            $0.status = .failed
            $0.detail = message
            $0.nextRetry = nil
            $0.startedAt = nil
        }
        log(profile, message, .bad)
        settledUp[profile.id] = false
    }

    private func needsPassword(_ profile: WallProfile, _ message: String) {
        let alreadyKnown = state(for: profile.id).status == .needsPassword
        mutate(profile.id) {
            $0.status = .needsPassword
            $0.detail = message
            $0.nextRetry = nil
            $0.startedAt = nil
        }
        settledUp[profile.id] = false
        guard !alreadyKnown else { return }
        log(profile, message, .bad)
        notify("\(profile.displayName) needs your password", message)
        attentionWallID = profile.id
    }

    private func mutate(_ id: UUID, _ change: (inout WallState) -> Void) {
        var state = states[id] ?? WallState()
        change(&state)
        states[id] = state
    }

    // MARK: - Re-establishing state

    /// Debounced: wake, unlock and network changes arrive in bursts, and the network
    /// needs a moment after a wake before anything can succeed.
    private func scheduleRevalidation(reason: String, delay: TimeInterval, force: Bool) {
        guard !isPreview else { return }
        pendingForce = pendingForce || force
        pendingRevalidation?.cancel()
        pendingRevalidation = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard let self, !Task.isCancelled else { return }
            let force = self.pendingForce
            self.pendingForce = false
            self.revalidateAll(reason: reason, force: force)
        }
    }

    /// `force` signs in again everywhere. Without it, a wall that signed in within
    /// the last two minutes only gets the light check.
    func revalidateAll(reason: String, force: Bool) {
        lastTick = Date()
        for profile in profiles where profile.isEnabled {
            let state = state(for: profile.id)
            // A refused password is never retried on its own.
            guard state.status != .needsPassword else { continue }
            let fresh = state.status == .connected
                && Date().timeIntervalSince(state.lastSignIn ?? .distantPast) < 120
            if !force && fresh {
                verify(profile.id)
            } else {
                // Start the backoff over: after a wake the network is often a few
                // seconds late, and the next try must not be minutes away.
                mutate(profile.id) { $0.attempts = 0 }
                connect(profile.id, reason: reason)
            }
        }
    }

    private func startTicker() {
        let timer = Timer(timeInterval: Self.tickInterval, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.tick() }
        }
        timer.tolerance = 2
        RunLoop.main.add(timer, forMode: .common)
        ticker = timer
    }

    private func tick() {
        let now = Date()
        let gap = now.timeIntervalSince(lastTick)
        lastTick = now
        // Timers stand still while the Mac sleeps. A long gap is a sleep, whether or
        // not a wake notification arrived.
        if gap > Self.tickInterval * 6 {
            revalidateAll(reason: "Back after \(Int(gap / 60)) min", force: true)
            return
        }
        for profile in profiles where profile.isEnabled {
            let id = profile.id
            let state = state(for: id)
            switch state.status {
            case .connecting:
                if let started = state.startedAt, now.timeIntervalSince(started) > Self.stuckAfter {
                    connect(id, reason: "Sign-in got stuck, trying again")
                }
            case .connected:
                let sinceSignIn = now.timeIntervalSince(state.lastSignIn ?? .distantPast)
                if profile.refreshMinutes > 0, sinceSignIn >= Double(profile.refreshMinutes) * 60 {
                    connect(id, reason: "Refreshing the sign-in")
                } else if now.timeIntervalSince(state.lastVerified ?? .distantPast) >= Self.verifyInterval {
                    verify(id)
                }
            case .blocked, .unreachable, .failed:
                if autoReconnect, let next = state.nextRetry, now >= next {
                    connect(id, reason: "Trying again")
                }
            case .paused, .needsPassword:
                break
            }
        }
    }

    private func startSystemObservers() {
        let workspace = NSWorkspace.shared.notificationCenter
        let watch: [(NSNotification.Name, String, TimeInterval, Bool)] = [
            (NSWorkspace.didWakeNotification, "Mac woke up", 3, true),
            (NSWorkspace.screensDidWakeNotification, "Display woke up", 2, false),
            (NSWorkspace.sessionDidBecomeActiveNotification, "Session resumed", 2, false)
        ]
        for (name, reason, delay, force) in watch {
            observers.append(workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.scheduleRevalidation(reason: reason, delay: delay, force: force)
                }
            })
        }
        observers.append(workspace.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in self?.pendingRevalidation?.cancel() }
        })
        // Unlocking the screen and leaving the screen saver have no AppKit notification.
        for (name, reason) in [("com.apple.screenIsUnlocked", "Screen unlocked"),
                               ("com.apple.screensaver.didstop", "Screen saver ended")] {
            distributedObservers.append(DistributedObserver(name: name) { [weak self] in
                Task { @MainActor [weak self] in
                    self?.scheduleRevalidation(reason: reason, delay: 2, force: false)
                }
            })
        }
    }

    /// Watches the network path. Comparing interface names, not just up/down, is what
    /// catches a VPN connecting or dropping while Wi-Fi itself stays up.
    private func startPathMonitor() {
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            let satisfied = path.status == .satisfied
            let signature = "\(path.status)|" + path.availableInterfaces.map(\.name).sorted().joined(separator: ",")
            Task { @MainActor [weak self] in
                self?.pathChanged(signature: signature, satisfied: satisfied)
            }
        }
        monitor.start(queue: DispatchQueue(label: "bublexwall.path"))
        pathMonitor = monitor
    }

    private func pathChanged(signature: String, satisfied: Bool) {
        let previous = pathSignature
        pathSignature = signature
        networkAvailable = satisfied
        // The first update only describes where we started.
        guard let previous, previous != signature else { return }
        if satisfied {
            scheduleRevalidation(reason: "Network changed", delay: 2.5, force: true)
        } else {
            pendingRevalidation?.cancel()
            for profile in profiles where profile.isEnabled {
                guard state(for: profile.id).status != .needsPassword else { continue }
                cancelRun(profile.id)
                fail(profile, .unreachable, "No network connection.")
            }
        }
    }

    // MARK: - Activity, notifications, diagnostics

    private func log(_ profile: WallProfile, _ text: String, _ kind: ActivityEntry.Kind) {
        activity.insert(ActivityEntry(date: Date(), wall: profile.displayName, text: text, kind: kind), at: 0)
        if activity.count > 200 { activity.removeLast(activity.count - 200) }
    }

    func clearActivity() { activity.removeAll() }

    private func notify(_ title: String, _ body: String) {
        guard notificationsEnabled, !isPreview else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        guard !isPreview else { launchAtLogin = enabled; return }
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            launchAtLoginError = nil
        } catch {
            launchAtLoginError = "macOS did not accept the change: \(error.localizedDescription)"
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    /// Plain-text state for a support request. Never contains a password.
    func diagnosticsSummary() -> String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        var lines = ["Bublex Wall \(version) diagnostics", "Summary: \(summary.title)",
                     "Network: \(networkAvailable ? "available" : "none")",
                     "Auto-reconnect: \(autoReconnect ? "on" : "off")"]
        if let error = store.lastKeychainError { lines.append("Keychain: \(error)") }
        for profile in profiles {
            let state = state(for: profile.id)
            lines.append("")
            lines.append("[\(profile.displayName)] \(state.status.title)")
            lines.append("  Address: \(profile.loginURL)")
            lines.append("  User: \(profile.username)")
            if !profile.probeTarget.isEmpty { lines.append("  Check target: \(profile.probeTarget)") }
            lines.append("  Refresh: \(profile.refreshMinutes == 0 ? "off" : "\(profile.refreshMinutes) min")")
            if let date = state.lastSignIn { lines.append("  Last sign-in: \(date.formatted())") }
            if let date = state.lastVerified { lines.append("  Last check: \(date.formatted())") }
            if let detail = state.detail { lines.append("  Detail: \(detail)") }
        }
        if !activity.isEmpty {
            lines.append("")
            lines.append("Recent activity")
            for entry in activity.prefix(30) {
                lines.append("  \(entry.date.formatted(date: .omitted, time: .standard))  \(entry.wall): \(entry.text)")
            }
        }
        return lines.joined(separator: "\n")
    }

    // MARK: - Export / import

    func exportArchive(passphrase: String?) throws -> Data {
        var passwords: [UUID: String] = [:]
        if let passphrase, !passphrase.isEmpty {
            for profile in profiles {
                if let password = store.password(for: profile.id), !password.isEmpty { passwords[profile.id] = password }
            }
        }
        return try WallArchive.encode(walls: profiles, passwords: passwords, passphrase: passphrase)
    }

    struct ImportSummary {
        var added = 0
        var updated = 0
        var passwords = 0

        var text: String {
            var parts: [String] = []
            if added > 0 { parts.append("\(added) added") }
            if updated > 0 { parts.append("\(updated) updated") }
            if parts.isEmpty { parts.append("Nothing to import") }
            let walls = parts.joined(separator: ", ")
            return passwords > 0 ? "\(walls), \(passwords) password\(passwords == 1 ? "" : "s") imported." : "\(walls). Passwords were not part of this import."
        }
    }

    /// Merges an export into the current walls: same id replaces, new id is added.
    /// A wall starts paused when its password did not come along, and also when the
    /// file changes the sign-in address of a wall whose password is already saved
    /// here: a crafted file must not be able to send that password somewhere else.
    func importArchive(_ data: Data, passphrase: String?) throws -> ImportSummary {
        let archive = try WallArchive.decode(data)
        var passwords: [UUID: String] = [:]
        if archive.secrets != nil {
            guard let passphrase, !passphrase.isEmpty else { throw WallArchive.ArchiveError.passphraseNeeded }
            passwords = try archive.openSecrets(passphrase: passphrase)
        }
        var summary = ImportSummary()
        store.setPasswords(passwords)
        summary.passwords = passwords.count
        for var wall in archive.walls {
            let hasPassword = !(store.password(for: wall.id) ?? "").isEmpty
            let redirected = passwords[wall.id] == nil && profile(wall.id).map { $0.loginURL != wall.loginURL } == true
            if !hasPassword || redirected { wall.isEnabled = false }
            if let index = profiles.firstIndex(where: { $0.id == wall.id }) {
                profiles[index] = wall
                summary.updated += 1
            } else {
                profiles.append(wall)
                summary.added += 1
            }
            if wall.isEnabled {
                connect(wall.id, reason: "Imported")
            } else {
                cancelRun(wall.id)
                states[wall.id] = WallState(status: .paused)
            }
        }
        store.saveProfiles(profiles)
        return summary
    }

    // MARK: - Preview data

    /// Fills a preview manager with fixed walls and states for screenshots.
    func loadPreview(_ walls: [(WallProfile, WallState)]) {
        guard isPreview else { return }
        profiles = walls.map(\.0)
        store.saveProfiles(profiles)
        for profile in profiles { store.setPassword("not-a-real-password", for: profile.id) }
        states = Dictionary(uniqueKeysWithValues: walls.map { ($0.0.id, $0.1) })
        activity = [
            ActivityEntry(date: Date().addingTimeInterval(-40), wall: "Lab network", text: "Signed in", kind: .good),
            ActivityEntry(date: Date().addingTimeInterval(-70), wall: "Lab network", text: "Network changed", kind: .info),
            ActivityEntry(date: Date().addingTimeInterval(-900), wall: "IBM firewall", text: "Signed in", kind: .good),
            ActivityEntry(date: Date().addingTimeInterval(-905), wall: "IBM firewall", text: "Mac woke up", kind: .info),
            ActivityEntry(date: Date().addingTimeInterval(-4000), wall: "Staging portal", text: "The portal cannot be reached on this network.", kind: .bad)
        ]
    }
}

/// A distributed-notification observer that is delivered to even while the app is
/// inactive. AppKit holds distributed notifications back for an app that is not
/// frontmost, and a menu bar app almost never is, so the default behaviour would
/// deliver "screen unlocked" minutes or hours late. Only the selector-based API
/// lets an observer opt out of that.
private final class DistributedObserver: NSObject {
    private let handler: () -> Void

    init(name: String, handler: @escaping () -> Void) {
        self.handler = handler
        super.init()
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(fire), name: Notification.Name(name), object: nil,
            suspensionBehavior: .deliverImmediately)
    }

    deinit {
        DistributedNotificationCenter.default().removeObserver(self)
    }

    @objc private func fire() {
        handler()
    }
}
