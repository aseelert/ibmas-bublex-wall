// Checks the parts of Bublex Wall that decide what is true: how a portal's answer is
// read, how credentials are encoded, reachability, check targets and the export
// format. Run through scripts/check-logic.sh, which starts the mock portal first.
import Foundation
var failures = 0
func check(_ name: String, _ ok: Bool, _ detail: String = "") {
    print((ok ? "PASS " : "FAIL ") + name + (detail.isEmpty ? "" : "  [\(detail)]"))
    if !ok { failures += 1 }
}
let port = CommandLine.arguments[1]
var wall = WallProfile()
wall.host = "127.0.0.1"; wall.port = port; wall.username = "DOM\\alex"
wall.customLoginURL = "http://127.0.0.1:\(port)/php/uid.php?vsys=1&rule=0"

// 1. Optional: a login page saved from a real portal (plain GET, no credentials)
//    must not read as "signed in".
if CommandLine.arguments.count > 2, let real = try? String(contentsOfFile: CommandLine.arguments[2], encoding: .utf8) {
    let o = PortalClient.classify(statusCode: 200, body: real, profile: wall)
    if case .rejected = o { check("real portal login page = not signed in", true, "\(o)") } else { check("real portal login page = not signed in", false, "\(o)") }
}
// 2. live round trip against the mock
let good = try await PortalClient.signIn(profile: wall, password: "p&ss+w=rd %x")
check("right password with & + = % and DOM\\user accepted", good == .accepted, "\(good)")
let bad = try await PortalClient.signIn(profile: wall, password: "wrong")
check("wrong password (HTTP 200 + form) rejected", bad == .rejected("Authentication failed: Invalid username or password"), "\(bad)")
var c = wall; c.customLoginURL = "http://127.0.0.1:\(port)/challenge"
let ch = try await PortalClient.signIn(profile: c, password: "x")
check("challenge detected", ch == .challenge("Enter your token"), "\(ch)")
c.customLoginURL = "http://127.0.0.1:\(port)/500"
let se = try await PortalClient.signIn(profile: c, password: "x")
check("HTTP 500 = server error", se == .serverError(500), "\(se)")
// markers
var m = wall; m.successMarker = "user authenticated"
check("success marker present", try await PortalClient.signIn(profile: m, password: "p&ss+w=rd %x") == .accepted)
m.successMarker = "welcome aboard"
if case .rejected = try await PortalClient.signIn(profile: m, password: "p&ss+w=rd %x") { check("success marker missing = rejected", true) } else { check("success marker missing = rejected", false) }
m.successMarker = ""; m.failureMarker = "successfully authenticated"
if case .rejected = try await PortalClient.signIn(profile: m, password: "p&ss+w=rd %x") { check("failure marker wins", true) } else { check("failure marker wins", false) }
// 3. reachability
check("tcp check open port", await PortalClient.tcpCheck(host: "127.0.0.1", port: port) != nil)
let t0 = Date()
check("tcp check closed port", await PortalClient.tcpCheck(host: "127.0.0.1", port: "1", timeout: 3) == nil, String(format: "%.2fs", Date().timeIntervalSince(t0)))
let t1 = Date()
check("tcp check unroutable host times out", await PortalClient.tcpCheck(host: "10.255.255.1", port: "443", timeout: 2) == nil, String(format: "%.2fs", Date().timeIntervalSince(t1)))
// 4. probes
if case .ok = await PortalClient.probe(target: "127.0.0.1:\(port)", portalHost: "127.0.0.1", trustSelfSigned: true) { check("probe host:port ok", true) } else { check("probe host:port ok", false) }
if case .blocked = await PortalClient.probe(target: "127.0.0.1:1", portalHost: "127.0.0.1", trustSelfSigned: true) { check("probe closed port blocked", true) } else { check("probe closed port blocked", false) }
if case .ok = await PortalClient.probe(target: "http://127.0.0.1:\(port)/open", portalHost: "fw.example.com", trustSelfSigned: true) { check("probe url ok", true) } else { check("probe url ok", false) }
let pr = await PortalClient.probe(target: "http://127.0.0.1:\(port)/portal-redirect", portalHost: "127.0.0.1", trustSelfSigned: true)
check("probe redirected to portal = blocked", pr == .blocked("is sent back to the sign-in portal"), "\(pr)")
// 5. address parsing
let p1 = WallProfile.parseAddress("fw.example.com:6082")!; check("parse host:port", p1.host == "fw.example.com" && p1.port == "6082")
let p2 = WallProfile.parseAddress("https://[fd00::1]:8443/x?y=1")!; check("parse ipv6 url", p2.host == "fd00::1" && p2.port == "8443")
let p3 = WallProfile.parseAddress("fw.example.com")!; check("parse bare host", p3.port == "443")
var v6 = WallProfile(); v6.host = "fd00::1"; v6.port = "8443"; check("ipv6 base url bracketed", v6.baseURL == "https://[fd00::1]:8443")
// 6. archive round trip
let ids = [UUID(), UUID()]
var a = WallProfile(); a.id = ids[0]; a.name = "A"; a.host = "a.example.com"
var b = WallProfile(); b.id = ids[1]; b.name = "B"; b.host = "b.example.com"; b.probeTarget = "x:1"
let plainData = try WallArchive.encode(walls: [a, b], passwords: [:], passphrase: nil)
let plain = try WallArchive.decode(plainData)
check("export without passwords", plain.walls == [a, b] && plain.secrets == nil && !String(decoding: plainData, as: UTF8.self).contains("s3cret"))
let sealedData = try WallArchive.encode(walls: [a, b], passwords: [ids[0]: "s3cret-one", ids[1]: "s3cret-two"], passphrase: "correct horse")
let sealed = try WallArchive.decode(sealedData)
check("export with passwords is not plaintext", !String(decoding: sealedData, as: UTF8.self).contains("s3cret"))
check("right passphrase opens", (try? sealed.openSecrets(passphrase: "correct horse")) == [ids[0]: "s3cret-one", ids[1]: "s3cret-two"])
check("wrong passphrase refused", (try? sealed.openSecrets(passphrase: "nope")) == nil)
check("garbage is not an archive", (try? WallArchive.decode(Data("{\"walls\":[]}".utf8))) == nil)
let old = try JSONDecoder().decode(WallProfile.self, from: Data("{\"host\":\"h\",\"username\":\"u\"}".utf8))
check("sparse profile decodes with defaults", old.port == "443" && old.refreshMinutes == 15 && old.isEnabled && old.bodyTemplate == WallProfile.defaultBodyTemplate)
print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED")
exit(failures == 0 ? 0 : 1)
