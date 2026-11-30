//
//  MyJarvisApp.swift
//  MyJarvis
//
//  Created by Sanghyeon Jung on 11/30/26.
//

import SwiftUI

@main
struct MyJarvisApp: App {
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
