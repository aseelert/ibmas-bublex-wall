import Foundation

// MARK: - Profile

/// One "wall": a firewall whose web sign-in page has to be visited before traffic
/// passes. Everything here is non-secret and lives in UserDefaults; the password is
/// kept separately in the Keychain (see `ProfileStore`).
struct WallProfile: Codable, Identifiable, Equatable {
    /// Form body the Palo Alto "Authentication Portal" page posts from a browser.
    /// `{user}`, `{escapedUser}` and `{password}` are filled in form-encoded.
    static let defaultBodyTemplate = "inputStr=&escapeUser={escapedUser}&preauthid=&user={user}&passwd={password}&ok=Login"
    /// The fixed sign-in endpoint used when no full URL was entered.
    static let defaultLoginPath = "/php/uid.php?vsys=1&rule=0"
    /// Port a new wall starts with: where a Palo Alto portal usually listens.
    static let defaultPortalPort = "6081"

    var id = UUID()
    var name = ""
    var host = ""
    var port = "443"
    /// Set only when the wall was entered as a full URL: used for sign-in exactly as typed.
    var customLoginURL: String?
    var username = ""
    /// Off = paused: the app neither signs in nor checks this wall.
    var isEnabled = true
    var trustSelfSigned = true
    /// Sign in again after this many minutes so the firewall's session never times
    /// out unnoticed. 0 turns the timer off.
    var refreshMinutes = 15
    /// Optional address that only answers while this wall is open ("host:port" or a
    /// URL). It is what tells "signed in" apart from "actually working".
    var probeTarget = ""
    var bodyTemplate = WallProfile.defaultBodyTemplate
    /// Optional text that must appear in the portal's answer for a sign-in to count.
    var successMarker = ""
    /// Optional text that marks the portal's answer as a refusal.
    var failureMarker = ""

    init() {}

    // Every key is optional when decoding so files exported by older or newer
    // versions still import.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        host = try c.decodeIfPresent(String.self, forKey: .host) ?? ""
        port = try c.decodeIfPresent(String.self, forKey: .port) ?? "443"
        customLoginURL = try c.decodeIfPresent(String.self, forKey: .customLoginURL)
        username = try c.decodeIfPresent(String.self, forKey: .username) ?? ""
        isEnabled = try c.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true
        trustSelfSigned = try c.decodeIfPresent(Bool.self, forKey: .trustSelfSigned) ?? true
        refreshMinutes = try c.decodeIfPresent(Int.self, forKey: .refreshMinutes) ?? 15
        probeTarget = try c.decodeIfPresent(String.self, forKey: .probeTarget) ?? ""
        bodyTemplate = try c.decodeIfPresent(String.self, forKey: .bodyTemplate) ?? Self.defaultBodyTemplate
        successMarker = try c.decodeIfPresent(String.self, forKey: .successMarker) ?? ""
        failureMarker = try c.decodeIfPresent(String.self, forKey: .failureMarker) ?? ""
    }

    var displayName: String { name.isEmpty ? (host.isEmpty ? "New wall" : host) : name }
    var address: String { "\(host):\(port)" }

    var baseURL: String {
        // An IPv6 literal needs its brackets back inside a URL.
        let urlHost = host.contains(":") ? "[\(host)]" : host
        return "https://\(urlHost):\(port)"
    }

    var loginURL: String { customLoginURL ?? (baseURL + Self.defaultLoginPath) }

    /// The form body for a sign-in, with the credentials filled in.
    func renderBody(password: String) -> String {
        let template = bodyTemplate.isEmpty ? Self.defaultBodyTemplate : bodyTemplate
        // The portal's own page doubles backslashes ("DOMAIN\user") for escapeUser.
        let escaped = username.replacingOccurrences(of: "\\", with: "\\\\")
        return template
            .replacingOccurrences(of: "{escapedUser}", with: Self.formEncode(escaped))
            .replacingOccurrences(of: "{user}", with: Self.formEncode(username))
            .replacingOccurrences(of: "{password}", with: Self.formEncode(password))
    }

    /// Strict form encoding. `.urlQueryAllowed` leaves `&`, `+` and `=` alone, which
    /// silently cut a password containing them in two.
    static func formEncode(_ value: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
    }

    /// Pulls host and port out of a bare host, "host:port" or a complete URL.
    static func parseAddress(_ input: String) -> (host: String, port: String, scheme: String)? {
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if !text.contains("://") { text = "https://\(text)" }
        guard let components = URLComponents(string: text),
              var host = components.host, !host.isEmpty else { return nil }
        // URLComponents keeps the brackets of an IPv6 literal; NWEndpoint.Host only
        // reads the bracket-less form as an address.
        if host.hasPrefix("["), host.hasSuffix("]") { host = String(host.dropFirst().dropLast()) }
        let scheme = components.scheme ?? "https"
        let port = components.port.map(String.init) ?? (scheme == "http" ? "80" : "443")
        return (host, port, scheme)
    }
}

// MARK: - Live state

enum WallStatus: String, Equatable {
    /// Turned off by the user.
    case paused
    /// A sign-in or a check is running.
    case connecting
    /// The portal accepted the sign-in (and the check target answers, if one is set).
    case connected
    /// Signed in, but the check target behind the wall does not answer.
    case blocked
    /// The portal refused the credentials. Never retried automatically: repeating a
    /// wrong password can lock the account.
    case needsPassword
    /// The portal itself cannot be reached (other network, VPN down, asleep).
    case unreachable
    /// Anything else that went wrong.
    case failed

    var title: String {
        switch self {
        case .paused: return "Paused"
        case .connecting: return "Signing in"
        case .connected: return "Signed in"
        case .blocked: return "Not passing"
        case .needsPassword: return "Needs password"
        case .unreachable: return "Out of reach"
        case .failed: return "Failed"
        }
    }

    var isDown: Bool { self == .blocked || self == .unreachable || self == .failed }
}

struct WallState: Equatable {
    var status: WallStatus = .paused
    /// What is happening, or what went wrong.
    var detail: String?
    var lastSignIn: Date?
    var lastVerified: Date?
    var latencyMs: Int?
    var attempts = 0
    var nextRetry: Date?
    var startedAt: Date?
}

/// What the menu bar icon and the panel header say about all walls together.
enum WallSummary: Equatable {
    case empty          // no walls, or all paused
    case working        // at least one sign-in running
    case allUp
    case partial(up: Int, of: Int)
    case down
    case attention      // a wall needs its password

    var title: String {
        switch self {
        case .empty: return "Idle"
        case .working: return "Signing in"
        case .allUp: return "All walls open"
        case .partial(let up, let total): return "\(up) of \(total) open"
        case .down: return "Walls closed"
        case .attention: return "Needs password"
        }
    }
}

struct ActivityEntry: Identifiable, Equatable {
    enum Kind { case info, good, bad }
    let id = UUID()
    let date: Date
    let wall: String
    let text: String
    let kind: Kind
}

// MARK: - Small helpers

enum RelativeTime {
    /// "just now", "40 s ago", "12 min ago", "3 h ago".
    static func ago(_ date: Date, now: Date = Date()) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(date)))
        if seconds < 10 { return "just now" }
        return "\(span(seconds)) ago"
    }

    /// "in 40 s", "in 3 min".
    static func until(_ date: Date, now: Date = Date()) -> String {
        let seconds = Int(date.timeIntervalSince(now))
        if seconds <= 1 { return "now" }
        return "in \(span(seconds))"
    }

    private static func span(_ seconds: Int) -> String {
        if seconds < 60 { return "\(seconds) s" }
        if seconds < 3600 { return "\(seconds / 60) min" }
        let hours = seconds / 3600, minutes = (seconds % 3600) / 60
        return minutes == 0 ? "\(hours) h" : "\(hours) h \(minutes) min"
    }
}

/// What the About card shows: the running version and where its release notes live.
enum AppInfo {
    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
    static let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
    static let repoURL = "https://github.com/aseelert/ibmas-bublex-wall"
    static let releasesURL = repoURL + "/releases"
    static var releaseURL: String { releasesURL + "/tag/v" + version }
}
