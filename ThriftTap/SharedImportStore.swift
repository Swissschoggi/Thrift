import Foundation

enum SharedImportStore {
    static let appGroup = "group.com.thrifttap.ThriftTap"
    static let pendingURLKey = "pendingGoogleMapsListURL"
    static let pendingDateKey = "pendingGoogleMapsListCreatedAt"

    static let storageErrorMessage = "Thrift couldn't access shared storage — this usually means the App Group entitlement didn't get applied during signing."

    enum StorageError: LocalizedError {
        case unavailable
        case writeFailed
        case missing

        var errorDescription: String? {
            SharedImportStore.storageErrorMessage
        }
    }

    static var defaults: UserDefaults? {
        UserDefaults(suiteName: appGroup)
    }

    static func writePendingURL(_ url: String) -> StorageError? {
        guard let defaults else { return .unavailable }

        defaults.set(url, forKey: pendingURLKey)
        defaults.set(Date().timeIntervalSince1970, forKey: pendingDateKey)

        guard defaults.string(forKey: pendingURLKey) == url else {
            return .writeFailed
        }

        return nil
    }

    static func consumePendingURL() -> Result<String, StorageError> {
        guard let defaults else { return .failure(.unavailable) }
        guard let url = defaults.string(forKey: pendingURLKey), !url.isEmpty else {
            return .failure(.missing)
        }

        defaults.removeObject(forKey: pendingURLKey)
        defaults.removeObject(forKey: pendingDateKey)
        return .success(url)
    }
}
