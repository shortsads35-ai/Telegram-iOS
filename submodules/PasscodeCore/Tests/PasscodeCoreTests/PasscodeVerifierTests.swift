import XCTest
import LocalAuthentication
@testable import PasscodeCore

@available(macOS 10.15, *)
private final class VerifierTestStorage: PasscodeStorage {
    var items: [String: Data] = [:]

    func read(_ account: String, context: LAContext?) throws -> Data? {
        return self.items[account]
    }

    func write(_ data: Data, account: String, biometric: Bool) throws {
        self.items[account] = data
    }

    func remove(_ account: String) throws {
        self.items[account] = nil
    }
}

@available(macOS 10.15, *)
final class PasscodeVerifierTests: XCTestCase {
    private func makeStore() throws -> (PasscodeCredentialStore, VerifierTestStorage) {
        let storage = VerifierTestStorage()
        let store = PasscodeCredentialStore(storage: storage, iterations: { PasscodeCrypto.minimumIterations }, clock: { (1, 1000.0) })
        _ = try store.setPasscode("111111", kind: .digits6, session: nil)
        return (store, storage)
    }

    func testMatchesOnlyItsOwnCode() throws {
        let (store, _) = try self.makeStore()
        let first = try store.makeVerifier(code: "222222", kind: .digits6)
        let second = try store.makeVerifier(code: "333333", kind: .digits6)
        XCTAssertEqual(try store.matchVerifier("222222", verifiers: [first, second]), first.id)
        XCTAssertEqual(try store.matchVerifier("333333", verifiers: [first, second]), second.id)
        XCTAssertNil(try store.matchVerifier("111111", verifiers: [first, second]))
        XCTAssertNil(try store.matchVerifier("222222", verifiers: []))
    }

    func testMatchClearsTheAttemptItsCodeCounted() throws {
        let (store, storage) = try self.makeStore()
        let verifier = try store.makeVerifier(code: "222222", kind: .digits6)
        XCTAssertThrowsError(try store.verify("222222", scope: .appUnlock))
        XCTAssertNotNil(storage.items["attempts"])
        XCTAssertNil(try store.matchVerifier("444444", verifiers: [verifier]))
        XCTAssertNotNil(storage.items["attempts"])
        XCTAssertEqual(try store.matchVerifier("222222", verifiers: [verifier]), verifier.id)
        XCTAssertNil(storage.items["attempts"])
    }

    func testCurrentPasscodeCheckCountsNoAttempt() throws {
        let (store, storage) = try self.makeStore()
        XCTAssertTrue(try store.isCurrentPasscode("111111"))
        XCTAssertFalse(try store.isCurrentPasscode("222222"))
        XCTAssertNil(storage.items["attempts"])
    }
}
