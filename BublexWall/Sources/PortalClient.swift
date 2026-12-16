import Foundation
import Network

/// What the portal said to a sign-in.
enum SignInOutcome: Equatable {
    case accepted
    /// The portal refused. Not retried automatically.
    case rejected(String)
    /// The portal wants a second step (token, push) that only a browser can do.
    case challenge(String)
    case serverError(Int)
}

enum ProbeResult: Equatable {
    case ok(Int)
    case blocked(String)
}

struct PortalError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

/// All network traffic of the app: a TCP reachability check, the sign-in POST and the
/// optional check of an address behind the wall. Stateless, runs off the main actor.
enum PortalClient {

    // MARK: Reachability

    /// Opens a raw TCP connection and returns the time it took, or nil when it does
    /// not come up within `timeout`.
    static func tcpCheck(host: String, port: String, timeout: TimeInterval = 6) async -> Int? {
        guard !host.isEmpty, let nwPort = NWEndpoint.Port(port) else { return nil }
        let connection = NWConnection(host: NWEndpoint.Host(host), port: nwPort, using: .tcp)
        let queue = DispatchQueue(label: "bublexwall.reachability")
        let start = DispatchTime.now()

        return await withCheckedContinuation { (continuation: CheckedContinuation<Int?, Never>) in
            let once = ResumeOnce(continuation)
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    let ms = Int((DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000)
                    connection.cancel()
                    once.resume(ms)
                case .failed, .cancelled:
                    once.resume(nil)
                case .waiting:
                    // No route right now (asleep interface, VPN down): don't sit out
                    // the whole timeout, the caller retries anyway.
                    connection.cancel()
                    once.resume(nil)
                default:
                    break
                }
            }
            queue.asyncAfter(deadline: .now() + timeout) {
                connection.cancel()
                once.resume(nil)
            }
            connection.start(queue: queue)
        }
    }

    // MARK: Sign-in

    static func signIn(profile: WallProfile, password: String) async throws -> SignInOutcome {
        guard let url = URL(string: profile.loginURL), let host = url.host else {
            throw PortalError(message: "\"\(profile.loginURL)\" is not a valid sign-in address.")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpBody = Data(profile.renderBody(password: password).utf8)
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("Mozilla/5.0 (Macintosh) BublexWall", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await perform(request, trustedHost: profile.trustSelfSigned ? host : nil,
                                                 redirects: .sameHost(host))
        guard let http = response as? HTTPURLResponse else {
            throw PortalError(message: "The portal did not answer with a web page.")
        }
        let body = String(decoding: data.prefix(300_000), as: UTF8.self)
        return classify(statusCode: http.statusCode, body: body, profile: profile)
    }

    /// Decides whether the portal really let us in. The status code alone says
    /// nothing: Palo Alto's portal answers a wrong password with HTTP 200 and the
    /// same login page, which is how the app used to show "Connected" while the
    /// wall was closed.
    static func classify(statusCode: Int, body: String, profile: WallProfile) -> SignInOutcome {
        let lower = body.lowercased()
        let failure = profile.failureMarker.trimmingCharacters(in: .whitespaces).lowercased()
        let success = profile.successMarker.trimmingCharacters(in: .whitespaces).lowercased()

        if !failure.isEmpty, lower.contains(failure) {
            return .rejected("The portal answered with \"\(profile.failureMarker)\".")
        }
        if statusCode == 401 || statusCode == 403 {
            return .rejected("Incorrect username or password.")
        }
        guard (200..<400).contains(statusCode) else { return .serverError(statusCode) }

        if !success.isEmpty {
            return lower.contains(success)
                ? .accepted
                : .rejected("The portal's answer did not contain \"\(profile.successMarker)\".")
        }

        // Palo Alto Authentication Portal: the page carries its verdict in script variables.
        if let status = scriptVariable("respStatus", in: body), !status.isEmpty {
            let message = cleaned(scriptVariable("respMsg", in: body) ?? scriptVariable("errMsg", in: body) ?? "")
            if status.caseInsensitiveCompare("Error") == .orderedSame {
                return .rejected(message.isEmpty ? "Incorrect username or password." : message)
            }
            if status.caseInsensitiveCompare("Challenge") == .orderedSame {
                return .challenge(message)
            }
        }
        if let message = scriptVariable("errMsg", in: body).map(cleaned), !message.isEmpty {
            return .rejected(message)
        }

        // Any portal: still seeing a password field means we are still outside.
        if lower.contains("type=\"password\"") || lower.contains("type='password'") || lower.contains("type=password") {
            return .rejected("The portal showed its sign-in form again, so the sign-in was not accepted.")
        }
        return .accepted
    }

    private static func scriptVariable(_ name: String, in body: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: "var\\s+\(name)\\s*=\\s*[\"']([^\"']*)[\"']") else { return nil }
        let range = NSRange(body.startIndex..., in: body)
        guard let match = regex.firstMatch(in: body, range: range),
              let value = Range(match.range(at: 1), in: body) else { return nil }
        return String(body[value])
    }

    private static func cleaned(_ text: String) -> String {
        text.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: Check target

    /// Checks an address that should only answer while the wall is open.
    /// "host" or "host:port" is a TCP connect; an http(s) URL is fetched without
    /// following redirects, and a redirect to the portal counts as blocked.
    static func probe(target: String, portalHost: String, trustSelfSigned: Bool) async -> ProbeResult {
        let text = target.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = text.lowercased()
        if lower.hasPrefix("http://") || lower.hasPrefix("https://") {
            guard let url = URL(string: text), url.host != nil else { return .blocked("is not a valid address") }
            var request = URLRequest(url: url)
            request.httpMethod = "GET"
            request.setValue("Mozilla/5.0 (Macintosh) BublexWall", forHTTPHeaderField: "User-Agent")
            let start = DispatchTime.now()
            do {
                let (_, response) = try await perform(request, trustedHost: trustSelfSigned ? "*" : nil,
                                                      redirects: .none, timeout: 8)
                let ms = Int((DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000)
                if let http = response as? HTTPURLResponse, (300..<400).contains(http.statusCode),
                   let location = http.value(forHTTPHeaderField: "Location"),
                   let redirectHost = URL(string: location)?.host,
                   redirectHost.caseInsensitiveCompare(portalHost) == .orderedSame {
                    return .blocked("is sent back to the sign-in portal")
                }
                return .ok(ms)
            } catch {
                return .blocked("does not answer")
            }
        }
        guard let parsed = WallProfile.parseAddress(text) else { return .blocked("is not a valid address") }
        if let ms = await tcpCheck(host: parsed.host, port: parsed.port, timeout: 5) { return .ok(ms) }
        return .blocked("does not answer")
    }

    // MARK: Transport

    fileprivate enum RedirectPolicy {
        case none
        case sameHost(String)
    }

    private static func perform(_ request: URLRequest, trustedHost: String?, redirects: RedirectPolicy,
                                timeout: TimeInterval = 20) async throws -> (Data, URLResponse) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = timeout
        // Without a resource timeout and with waitsForConnectivity on, a request made
        // while the network was still coming back could hang for days and leave the
        // wall stuck on "Signing in".
        configuration.timeoutIntervalForResource = timeout + 10
        configuration.waitsForConnectivity = false
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        let delegate = SessionDelegate(trustedHost: trustedHost, redirects: redirects)
        let session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
        // A session keeps its delegate alive until it is invalidated.
        defer { session.finishTasksAndInvalidate() }
        return try await session.data(for: request)
    }

    /// Human-readable text for a transport error.
    static func describe(_ error: Error) -> String {
        guard let urlError = error as? URLError else { return error.localizedDescription }
        switch urlError.code {
        case .timedOut: return "The portal did not answer in time."
        case .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed: return "The portal cannot be reached on this network."
        case .networkConnectionLost, .notConnectedToInternet: return "The network connection was lost."
        case .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasUnknownRoot,
             .serverCertificateHasBadDate, .serverCertificateNotYetValid:
            return "The portal's certificate was not accepted. Turn on \"Trust self-signed certificate\" if it is an internal one."
        default: return urlError.localizedDescription
        }
    }
}

/// Resumes a continuation exactly once, whichever queue gets there first.
private final class ResumeOnce<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<T, Never>?

    init(_ continuation: CheckedContinuation<T, Never>) { self.continuation = continuation }

    func resume(_ value: T) {
        lock.lock()
        let pending = continuation
        continuation = nil
        lock.unlock()
        pending?.resume(returning: value)
    }
}

/// Accepts the self-signed certificate of the wall's own host (most firewall
/// appliances have one) and nothing else, and applies the redirect policy.
private final class SessionDelegate: NSObject, URLSessionDelegate, URLSessionTaskDelegate, @unchecked Sendable {
    private let trustedHost: String?
    private let redirects: PortalClient.RedirectPolicy

    init(trustedHost: String?, redirects: PortalClient.RedirectPolicy) {
        self.trustedHost = trustedHost
        self.redirects = redirects
    }

    func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        let space = challenge.protectionSpace
        if space.authenticationMethod == NSURLAuthenticationMethodServerTrust,
           let trust = space.serverTrust, let trustedHost,
           trustedHost == "*" || space.host.caseInsensitiveCompare(trustedHost) == .orderedSame {
            completionHandler(.useCredential, URLCredential(trust: trust))
            return
        }
        completionHandler(.performDefaultHandling, nil)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        switch redirects {
        case .none:
            completionHandler(nil)
        case .sameHost(let host):
            let sameHost = request.url?.host?.caseInsensitiveCompare(host) == .orderedSame
            completionHandler(sameHost ? request : nil)
        }
    }
}
