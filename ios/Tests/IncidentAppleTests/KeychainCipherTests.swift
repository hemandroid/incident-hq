import XCTest
import Security
@testable import IncidentApple

final class KeychainCipherTests: XCTestCase {
    private let service = "dev.incident.queue.tests"
    private let account = "incident_queue_v1"

    private func deleteKey() {
        SecItemDelete([kSecClass: kSecClassGenericPassword,
                       kSecAttrService: service, kSecAttrAccount: account] as CFDictionary)
    }

    override func setUp() { deleteKey() }
    override func tearDown() { deleteKey() }

    private func makeCipher() throws -> KeychainCipher {
        do {
            return try KeychainCipher(service: service, account: account)
        } catch let error as KeychainError where error.status == errSecMissingEntitlement {
            throw XCTSkip("keychain needs an app host on this destination")
        }
    }

    func testRoundTrip() throws {
        let cipher = try makeCipher()
        let plain = Data("hello incident".utf8)
        XCTAssertEqual(try cipher.open(cipher.seal(plain)), plain)
    }

    func testSealedBytesDifferFromPlainAndFromEachOther() throws {
        let cipher = try makeCipher()
        let plain = Data("hello incident".utf8)
        let a = try cipher.seal(plain), b = try cipher.seal(plain)
        XCTAssertNotEqual(a, plain)
        XCTAssertNotEqual(a, b)
    }

    func testSecondCipherReadsStoredKey() throws {
        let first = try makeCipher()
        let sealed = try first.seal(Data("shared".utf8))
        let second = try makeCipher()
        XCTAssertEqual(try second.open(sealed), Data("shared".utf8))
    }

    func testTamperedCiphertextIsRejected() throws {
        let cipher = try makeCipher()
        var sealed = try cipher.seal(Data("x".utf8))
        sealed[sealed.count - 1] ^= 1
        XCTAssertThrowsError(try cipher.open(sealed))
    }
}
