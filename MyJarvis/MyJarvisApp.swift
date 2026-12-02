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
    private let overlay: OverlayWindowController
    private let state: JarvisState

    init() {
        let state = JarvisState()
        let overlay = OverlayWindowController(state: state)
        let detector = WakeWordDetector()
        let claude = ClaudeClient()
        let speaker = SpeechSpeaker()

        // 자비스가 말하는 동안은 귀 막기
        speaker.onStart = {
            detector.isMuted = true
        }
        // 다 말하면 0.5초 뒤 다시 듣기 (스피커 소리 여운 무시)
        speaker.onFinish = {
            state.status = "네, 듣고 있어요"
            Task {
                try? await Task.sleep(for: .milliseconds(500))
                if !speaker.isSpeaking { detector.isMuted = false }
            }
        }

        detector.onDetected = {
            print("🔔 자비스 호출됨!")
            state.reset()
            overlay.show()
        }

        detector.onCommand = { command in
            print("💬 질문:", command)
            speaker.stop()  // 이전 답을 읽는 중이었다면 멈추기
            state.question = command
            state.status = "생각 중..."
            state.answer = ""

            Task {
                do {
                    for try await text in claude.ask(command) {
                        state.status = "자비스"
                        state.answer += text
                        speaker.append(text)
                    }
                    speaker.finish()
                } catch {
                    state.status = "문제가 생겼어요"
                    state.answer = error.localizedDescription
                    speaker.append(error.localizedDescription)
                    speaker.finish()
                }
            }
        }
        
        detector.onExit = {
            overlay.hide()
        }
        
        detector.onLevel = { level in
            state.micLevel = level
        }

        overlay.onHide = {
            speaker.stop()
            detector.isCommandMode = false
        }

        self.state = state
        self.overlay = overlay
        self.detector = detector

        Task {
            do {
                try await detector.start()
            } catch {
                print("호출어 시작 실패:", error)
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
