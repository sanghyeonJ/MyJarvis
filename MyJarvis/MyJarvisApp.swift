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
            Text("Porcupine \(String(cString: pv_porcupine_version()))")
            
            Divider()
            
            Button("종료") {
                NSApplication.shared.terminate(nil)
            }
            .keyboardShortcut("q")
        }
    }
}
