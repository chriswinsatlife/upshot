import Foundation

struct CloudCredentials: Sendable {
    let workerURL: String
    let uploadToken: String

    var isConfigured: Bool {
        !workerURL.isEmpty && !uploadToken.isEmpty
    }
}

@Observable
final class CloudCredentialStore {
    static let shared = CloudCredentialStore()

    private let defaults = UpshotStorage.defaults

    private enum Keys {
        static let uploadToken = "cloud_upload_token"
        static let workerURL = "cloudWorkerURL"
    }

    private(set) var _uploadToken: String = ""
    private(set) var _workerURL: String = ""

    var uploadToken: String {
        get { _uploadToken }
        set {
            _ = setUploadToken(newValue)
        }
    }

    @discardableResult
    func setUploadToken(_ newValue: String) -> Bool {
        let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed != _uploadToken else { return true }
        guard KeychainPasswordStore.setPassword(trimmed, for: Keys.uploadToken) else {
            return false
        }
        _uploadToken = trimmed
        return true
    }

    var workerURL: String {
        get { _workerURL }
        set {
            let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed != _workerURL else { return }
            _workerURL = trimmed
            defaults.set(trimmed, forKey: Keys.workerURL)
        }
    }

    var isConfigured: Bool {
        !_workerURL.isEmpty && !_uploadToken.isEmpty
    }

    func snapshot() -> CloudCredentials {
        CloudCredentials(
            workerURL: _workerURL,
            uploadToken: _uploadToken
        )
    }

    private init() {
        if UpshotStorage.isRenderingStates { return }
        _uploadToken = KeychainPasswordStore.password(for: Keys.uploadToken) ?? ""
        _workerURL = defaults.string(forKey: Keys.workerURL) ?? ""

        migrateFromLegacyDefaults()

        migrateFromLegacyS3Credentials()
    }

    private func migrateFromLegacyDefaults() {
        let oldTokenKey = "cloudUploadToken"
        if let oldToken = defaults.string(forKey: oldTokenKey), !oldToken.isEmpty, _uploadToken.isEmpty {
            if setUploadToken(oldToken) {
                defaults.removeObject(forKey: oldTokenKey)
            }
        }
    }

    private func migrateFromLegacyS3Credentials() {
        let legacyDefaultsKeys = [
            "cloud_s3_bucket",
            "cloud_s3_region",
            "cloud_s3_endpoint",
            "cloud_s3_public_url_base",
        ]
        for key in legacyDefaultsKeys {
            defaults.removeObject(forKey: key)
        }

        let legacyKeychainKeys = [
            "cloud_s3_access_key_id",
            "cloud_s3_secret_access_key",
        ]
        for key in legacyKeychainKeys {
            KeychainPasswordStore.removePassword(for: key)
        }
    }
}
