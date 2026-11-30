//
//  SettingsView.swift
//  MyJarvis
//
//  Created by Sanghyeon Jung on 12/1/26.
//

import SwiftUI

struct SettingsView: View {
    // 화면에 입력 중인 값 (화면 상태)
    @State private var anthropicKey = ""
    @State private var message = ""
    
    var body: some View {
        Form {
            Section("Anthropic API 키 (Claude 대화)") {
                SecureField("API 키 입력", text: $anthropicKey)
                HStack {
                    Button("저장") {
                        save(anthropicKey, for: .anthropicAPIKey, name: "Anthropic")
                    }
                    Button("삭제", role: .destructive) {
                        remove(.anthropicAPIKey, name: "Anthropic")
                    }
                }
            }
            
            if !message.isEmpty {
                Text(message)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 420)
        .onAppear {
            // 창이 열릴 때 저장된 키 불러오기
            anthropicKey = KeychainStore.load(.anthropicAPIKey) ?? ""
            // Dock 없는 앱이라 창을 맨 앞으로 가져오기
            NSApp.activate()
        }
    }
    
    private func save(_ value: String, for key: KeychainKey, name: String) {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            message = "\(name) 키가 비어 있어요."
            return
        }
        let success = KeychainStore.save(trimmed, for: key)
        message = success ? "\(name) 키를 저장했어요." : "\(name) 키 저장에 실패했어요."
    }

    private func remove(_ key: KeychainKey, name: String) {
        KeychainStore.delete(key)
        anthropicKey = ""
        message = "\(name) 키를 삭제했어요."
    }
}
