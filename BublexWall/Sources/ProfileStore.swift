import Foundation
import Security
import CryptoKit
import CommonCrypto

/// Persistence: wall profiles in UserDefaults, all passwords in one Keychain item.
///
/// One item, read once and cached, is deliberate. Every `SecItemCopyMatching` on an
/// item whose access list does not trust this exact binary raises a password prompt,
/// and the app is ad-hoc signed, so that is every rebuild. One cached read means one
/// prompt; a read per wall or per redraw meant a prompt storm.
@MainActor
final class ProfileStore {
    private static let profilesKey = "walls.v1"
    private static let legacyDoneKey = "legacyMigrationDone"
    private static let service = "BublexWall"
    private static let account = "wall-passwords"
    /// Item written by "IBMAS Firefighter Wall" (app versions 1.0–2.0).
    private static let legacyService = "IBMASFirewall"

    private let defaults: UserDefaults
    /// Preview/screenshot mode: nothing touches UserDefaults or the Keychain.
    private let inMemory: Bool
    private var memoryProfiles: [WallProfile] = []

    private var secrets: [String: String] = [:]
    private var secretsLoaded = false
    private var secretsReadFailed = false
    private(set) var lastKeychainError: String?

    init(inMemory: Bool = false, defaults: UserDefaults = .standard) {
        self.inMemory = inMemory
        self.defaults = defaults
    }

    // MARK: Profiles

    func loadProfiles() -> [WallProfile] {
        if inMemory { return memoryProfiles }
        guard let data = defaults.data(forKey: Self.profilesKey),
              let profiles = try? JSONDecoder().decode([WallProfile].self, from: data) else { return [] }
        return profiles
    }

    func saveProfiles(_ profiles: [WallProfile]) {
        if inMemory { memoryProfiles = profiles; return }
        if let data = try? JSONEncoder().encode(profiles) {
            defaults.set(data, forKey: Self.profilesKey)
        }
    }

    // MARK: Passwords

    func password(for id: UUID) -> String? {
        loadSecretsIfNeeded()
        return secrets[id.uuidString]
    }

    func setPassword(_ password: String, for id: UUID) {
        retryFailedReadBeforeWriting()
        guard secrets[id.uuidString] != password else { return }
        secrets[id.uuidString] = password
        writeSecrets()
    }

    func setPasswords(_ passwords: [UUID: String]) {
        guard !passwords.isEmpty else { return }
        retryFailedReadBeforeWriting()
        for (id, password) in passwords { secrets[id.uuidString] = password }
        writeSecrets()
    }

    func removePassword(for id: UUID) {
        loadSecretsIfNeeded()
        guard secrets.removeValue(forKey: id.uuidString) != nil else { return }
        writeSecrets()
    }

    private func loadSecretsIfNeeded() {
        guard !secretsLoaded else { return }
        secretsLoaded = true
        guard !inMemory else { return }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.service,
            kSecAttrAccount as String: Self.account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecSuccess, let data = result as? Data,
           let decoded = try? JSONDecoder().decode([String: String].self, from: data) {
            secrets = decoded
            lastKeychainError = nil
        } else if status != errSecItemNotFound {
            // Denied or cancelled. Remember it instead of asking again on every call.
            secretsReadFailed = true
            lastKeychainError = "The Keychain did not release the saved passwords (error \(status))."
        }
    }

    /// A denied read leaves the cache empty; writing it back would wipe every other
    /// password. Saving is always a user action, so asking once more is fine.
    private func retryFailedReadBeforeWriting() {
        loadSecretsIfNeeded()
        guard secretsReadFailed else { return }
        secretsLoaded = false
        secretsReadFailed = false
        loadSecretsIfNeeded()
    }

    private func writeSecrets() {
        guard !inMemory, let data = try? JSONEncoder().encode(secrets) else { return }
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.service,
            kSecAttrAccount as String: Self.account
        ]
        // Delete and add rather than update: the new item's access list then trusts
        // the binary that is running now.
        SecItemDelete(base as CFDictionary)
        var add = base
        add[kSecAttrLabel as String] = "Bublex Wall passwords"
        add[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlocked
        add[kSecValueData as String] = data
        let status = SecItemAdd(add as CFDictionary, nil)
        lastKeychainError = status == errSecSuccess ? nil : "Saving to the Keychain failed (error \(status))."
    }

    // MARK: Legacy migration

    /// Carries over the single firewall saved by "IBMAS Firefighter Wall". Runs once,
    /// and only when there are no walls yet. The old item is left in place.
    func migrateLegacyIfNeeded() -> WallProfile? {
        guard !inMemory, !defaults.bool(forKey: Self.legacyDoneKey) else { return nil }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.legacyService,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound {
            defaults.set(true, forKey: Self.legacyDoneKey)
            return nil
        }
        // Denied: leave the flag unset so the next launch can try again.
        guard status == errSecSuccess, let data = result as? Data,
              let text = String(data: data, encoding: .utf8) else { return nil }
        defaults.set(true, forKey: Self.legacyDoneKey)

        // Pipe-delimited "host|port|user|password[|loginURL]". Four fields predate
        // "Full URL" entry, five is the later format; both must keep working.
        let fields = text.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        guard fields.count == 4 || fields.count == 5,
              !fields[0].isEmpty, !fields[1].isEmpty, !fields[2].isEmpty else { return nil }

        var profile = WallProfile()
        profile.name = "IBM firewall"
        profile.host = fields[0]
        profile.port = fields[1]
        profile.username = fields[2]
        if fields.count == 5, !fields[4].isEmpty { profile.customLoginURL = fields[4] }
        setPassword(fields[3], for: profile.id)
        return profile
    }
}

// MARK: - Export / import

/// The file written by "Export walls". Passwords are left out unless the user gives a
/// passphrase; then they are sealed with AES-GCM under a key derived from it.
struct WallArchive: Codable {
    static let formatName = "bublex-wall"

    struct SealedSecrets: Codable {
        var kdf = "pbkdf2-hmac-sha256"
        var iterations: Int
        var salt: Data
        var sealed: Data
    }

    var format = WallArchive.formatName
    var version = 1
    var exportedAt = Date()
    var walls: [WallProfile]
    var secrets: SealedSecrets?

    enum ArchiveError: LocalizedError {
        case notAnArchive
        case passphraseNeeded
        case wrongPassphrase

        var errorDescription: String? {
            switch self {
            case .notAnArchive: return "This file is not a Bublex Wall export."
            case .passphraseNeeded: return "This export contains passwords. Enter its passphrase to import them."
            case .wrongPassphrase: return "The passphrase does not match this export."
            }
        }
    }

    static func encode(walls: [WallProfile], passwords: [UUID: String], passphrase: String?) throws -> Data {
        var archive = WallArchive(walls: walls)
        if let passphrase, !passphrase.isEmpty, !passwords.isEmpty {
            var salt = Data(count: 16)
            _ = salt.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, 16, $0.baseAddress!) }
            let iterations = 310_000
            let key = try deriveKey(passphrase: passphrase, salt: salt, iterations: iterations)
            let plain = try JSONEncoder().encode(Dictionary(uniqueKeysWithValues: passwords.map { ($0.key.uuidString, $0.value) }))
            guard let sealed = try AES.GCM.seal(plain, using: key).combined else { throw ArchiveError.notAnArchive }
            archive.secrets = SealedSecrets(iterations: iterations, salt: salt, sealed: sealed)
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(archive)
    }

    static func decode(_ data: Data) throws -> WallArchive {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let archive = try? decoder.decode(WallArchive.self, from: data),
              archive.format == formatName else { throw ArchiveError.notAnArchive }
        return archive
    }

    func openSecrets(passphrase: String) throws -> [UUID: String] {
        guard let secrets else { return [:] }
        // An absurd iteration count in a crafted file would freeze the app.
        guard (1...5_000_000).contains(secrets.iterations) else { throw ArchiveError.notAnArchive }
        let key = try Self.deriveKey(passphrase: passphrase, salt: secrets.salt, iterations: secrets.iterations)
        guard let box = try? AES.GCM.SealedBox(combined: secrets.sealed),
              let plain = try? AES.GCM.open(box, using: key),
              let decoded = try? JSONDecoder().decode([String: String].self, from: plain) else {
            throw ArchiveError.wrongPassphrase
        }
        var result: [UUID: String] = [:]
        for (key, value) in decoded {
            if let id = UUID(uuidString: key) { result[id] = value }
        }
        return result
    }

    private static func deriveKey(passphrase: String, salt: Data, iterations: Int) throws -> SymmetricKey {
        var derived = [UInt8](repeating: 0, count: 32)
        let password = Array(passphrase.utf8)
        let status = salt.withUnsafeBytes { saltBytes in
            CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2),
                                 password.map { Int8(bitPattern: $0) }, password.count,
                                 saltBytes.bindMemory(to: UInt8.self).baseAddress, salt.count,
                                 CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), UInt32(max(1, iterations)),
                                 &derived, derived.count)
        }
        guard status == kCCSuccess else { throw ArchiveError.notAnArchive }
        return SymmetricKey(data: derived)
    }
}
