import Foundation
import Security
import WorkoutCore

/// Keeps the GitHub key on this phone. It is never sent to the Watch or written to a file or log.
final class Keychain: KeyKeeper {
    private let query: [CFString: Any] = [
        kSecClass: kSecClassGenericPassword, kSecAttrService: "com.schran.lifting", kSecAttrAccount: "github",
    ]

    var key: String? {
        get {
            var query = query
            query[kSecReturnData] = true
            var found: CFTypeRef?
            guard SecItemCopyMatching(query as CFDictionary, &found) == errSecSuccess, let data = found as? Data else { return nil }
            return String(data: data, encoding: .utf8)
        }
        set {
            SecItemDelete(query as CFDictionary)
            guard let newValue else { return }
            var query = query
            query[kSecValueData] = Data(newValue.utf8)
            // Uploads also run while the phone is locked.
            query[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlock
            SecItemAdd(query as CFDictionary, nil)
        }
    }
}
