import CryptoKit
import Foundation
import Security

protocol PayloadCipher {
    func seal(_ plain: Data) throws -> Data
    func open(_ sealed: Data) throws -> Data
}

struct KeychainError: Error, Equatable {
    let status: OSStatus
}

/// AES-GCM with a 256-bit key kept in the Keychain. Deliberately not the data-protection keychain:
/// sandboxed macOS apps without a keychain-access-groups entitlement could not use it.
final class KeychainCipher: PayloadCipher {
    private let key: SymmetricKey

    init(service: String = "dev.incident.queue", account: String = "incident_queue_v1") throws {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account,
        ]
        if let stored = try Self.read(query) {
            key = SymmetricKey(data: stored)
            return
        }
        let fresh = SymmetricKey(size: .bits256)
        var add = query
        add[kSecValueData] = fresh.withUnsafeBytes { Data($0) }
        add[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        switch SecItemAdd(add as CFDictionary, nil) {
        case errSecSuccess:
            key = fresh
        case errSecDuplicateItem:
            // Another thread or process created the key between our read and add: use theirs.
            guard let stored = try Self.read(query) else { throw KeychainError(status: errSecItemNotFound) }
            key = SymmetricKey(data: stored)
        case let status:
            throw KeychainError(status: status)
        }
    }

    func seal(_ plain: Data) throws -> Data {
        // combined is nil only for a non-standard nonce size; ours is the default 12 bytes.
        try AES.GCM.seal(plain, using: key).combined!
    }

    func open(_ sealed: Data) throws -> Data {
        try AES.GCM.open(AES.GCM.SealedBox(combined: sealed), using: key)
    }

    private static func read(_ query: [CFString: Any]) throws -> Data? {
        var request = query
        request[kSecReturnData] = true
        request[kSecMatchLimit] = kSecMatchLimitOne
        var result: CFTypeRef?
        switch SecItemCopyMatching(request as CFDictionary, &result) {
        case errSecSuccess: return result as? Data
        case errSecItemNotFound: return nil
        case let status: throw KeychainError(status: status)
        }
    }
}
