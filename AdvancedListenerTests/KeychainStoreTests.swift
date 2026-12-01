import XCTest
import Security
@testable import AdvancedListener

final class KeychainStoreTests: XCTestCase {
    func testSaveReadDeleteAPIKey() throws {
        let store = KeychainStore(service: "AdvancedListenerTests.\(UUID().uuidString)")
        do {
            try store.saveAPIKey("sk-test")
        } catch KeychainStore.StoreError.unexpectedStatus(let status) where status == errSecMissingEntitlement {
            throw XCTSkip("Catalyst test host does not have a Keychain entitlement.")
        }
        XCTAssertEqual(try store.readAPIKey(), "sk-test")
        try store.deleteAPIKey()
        XCTAssertThrowsError(try store.readAPIKey())
    }
}
