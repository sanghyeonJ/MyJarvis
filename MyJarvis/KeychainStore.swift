//
//  KeychainStore.swift
//  MyJarvis
//
//  Created by Sanghyeon Jung on 12/1/26.
//

import Foundation
import Security

// 키체인에 저장할 항목 이름 목록
enum KeychainKey: String {
    case picovoiceAccessKey = "picovoice-access-key"
    case anthropicAPIKey = "anthropic-api-key"
}

// 키체인 저장/읽기/삭제 기능 모음
enum KeychainStore {
    private static let service = "com.jeong.MyJarvis"
    
    // 저장 (같은 이름이 있으면 지우고 새로 저장)
    @discardableResult
    static func save(_ value: String, for key: KeychainKey) -> Bool {
        let query = baseQuery(for: key)
        SecItemDelete(query as CFDictionary)

        var attributes = query
        attributes[kSecValueData as String] = Data(value.utf8)
        return SecItemAdd(attributes as CFDictionary, nil) == errSecSuccess
    }
    
    // 읽기 (없으면 nil)
    static func load(_ key: KeychainKey) -> String? {
        var query = baseQuery(for: key)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }
    
    // 삭제
    static func delete(_ key: KeychainKey) {
        SecItemDelete(baseQuery(for: key) as CFDictionary)
    }
    
    // 공통으로 쓰는 검색 조건
    private static func baseQuery(for key: KeychainKey) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key.rawValue
        ]
    }
}
