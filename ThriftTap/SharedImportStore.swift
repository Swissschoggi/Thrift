import Foundation

enum SharedImportStore {
    static let appGroupCandidates = [
        "group.com.thrifttap.ThriftTap",
        "group.com.thrifttap.ThriftTap.LUHP6G9833",
        "group.LUHP6G9833.com.thrifttap.ThriftTap",
    ]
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

    static var resolvedAppGroup: String? {
        appGroupCandidates.first { group in
            FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) != nil
        }
    }

    static var defaults: UserDefaults? {
        guard let group = resolvedAppGroup else { return nil }
        return UserDefaults(suiteName: group)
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
