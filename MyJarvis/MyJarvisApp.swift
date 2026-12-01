//
//  MyJarvisApp.swift
//  MyJarvis
//
//  Created by Sanghyeon Jung on 11/30/26.
//

import SwiftUI

@main
struct MyJarvisApp: App {
    private let detector: WakeWordDetector
    
    init() {
        let detector = WakeWordDetector()
        detector.onDetected = {
            print("🔔 자비스 호출됨!")
        }
        self.detector = detector
        
        Task {
            do {
                try await detector.start()
            } catch {
                print("호출어 시작 실패: ", error)
            }
        }
    }
    
    var body: some Scene {
        MenuBarExtra("Jarvis", systemImage: "waveform.circle") {
            Text("Jarvis 대기 중")
            
            Divider()
            
            SettingsLink {
                Text("설정...")
            }
            .keyboardShortcut(",")
            
            Button("종료") {
                NSApplication.shared.terminate(nil)
            }
            .keyboardShortcut("q")
        }
        Settings {
            SettingsView()
        }
    }
}
