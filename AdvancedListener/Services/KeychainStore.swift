import Foundation
import Security

struct KeychainStore {
    static let defaultService = "com.setharobinson.AdvancedListener.openai"

    enum StoreError: LocalizedError {
        case unexpectedStatus(OSStatus)
        case missingData

        var errorDescription: String? {
            switch self {
            case .unexpectedStatus(let status):
                "Keychain error \(status)."
            case .missingData:
                "The API key was not found."
            }
        }
    }

    private let service: String
    private let account: String

    init(service: String = Self.defaultService, account: String = "api-key") {
        self.service = service
        self.account = account
    }

    func saveAPIKey(_ apiKey: String) throws {
        let data = Data(apiKey.utf8)
        var query = baseQuery()
        query[kSecValueData as String] = data
        query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly

        let status = SecItemAdd(query as CFDictionary, nil)
        if status == errSecDuplicateItem {
            let updateStatus = SecItemUpdate(
                baseQuery() as CFDictionary,
                [kSecValueData as String: data] as CFDictionary
            )
            guard updateStatus == errSecSuccess else {
                throw StoreError.unexpectedStatus(updateStatus)
            }
        } else if status != errSecSuccess {
            throw StoreError.unexpectedStatus(status)
        }
    }

    func readAPIKey() throws -> String {
        var query = baseQuery()
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess else {
            if status == errSecItemNotFound { throw StoreError.missingData }
            throw StoreError.unexpectedStatus(status)
        }
        guard let data = item as? Data, let apiKey = String(data: data, encoding: .utf8) else {
            throw StoreError.missingData
        }
        return apiKey
    }

    func deleteAPIKey() throws {
        let status = SecItemDelete(baseQuery() as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw StoreError.unexpectedStatus(status)
        }
    }

    private func baseQuery() -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]

        #if targetEnvironment(macCatalyst)
        query[kSecUseDataProtectionKeychain as String] = true
        #endif

        return query
    }
}
