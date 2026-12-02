//
//  OverlayWindowController.swift
//  MyJarvis
//
//  Created by Sanghyeon Jung on 12/2/26.
//

import AppKit
import SwiftUI

// 전체 화면을 덮는 자비스 창을 열고 닫는 역할
@MainActor
final class OverlayWindowController {
    private var window: OverlayWindow?
    // 창이 닫힐 때 실행할 동작 (밖에서 정해줌)
    var onHide: (() -> Void)?
    
    private let state: JarvisState

    init(state: JarvisState) {
        self.state = state
    }

    // 창 띄우기
    func show() {
        guard let screen = NSScreen.main else { return }

        if window == nil {
            let window = OverlayWindow(
                contentRect: screen.frame,
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            window.level = .screenSaver  // 메뉴바, Dock보다 위에 뜨게
            window.backgroundColor = .black
            window.isOpaque = true
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(
                rootView: JarvisView(state: state, onClose: { [weak self] in self?.hide() })
            )
            window.onEscape = { [weak self] in self?.hide() }
            self.window = window
        }

        window?.setFrame(screen.frame, display: true)
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    // 창 닫기 (원래 화면으로 복귀)
    func hide() {
        window?.orderOut(nil)
        onHide?()
    }
}

// 테두리 없는 창은 원래 키보드 입력을 못 받아서, 받을 수 있게 바꾼 창
final class OverlayWindow: NSWindow {
    var onEscape: (() -> Void)?

    override var canBecomeKey: Bool { true }

    // Esc 키를 누르면 호출됨
    override func cancelOperation(_ sender: Any?) {
        onEscape?()
    }
}

// 자비스 화면 (임시 기본형, 스타일은 나중에 같이 정해요)
struct JarvisView: View {
    let state: JarvisState
    let onClose: () -> Void

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 24) {
                Circle()
                    .stroke(Color.cyan, lineWidth: 4)
                    .frame(width: 160, height: 160)

                Text(state.status)
                    .font(.system(size: 32, weight: .medium))
                    .foregroundStyle(.white)

                if !state.question.isEmpty {
                    Text("“\(state.question)”")
                        .font(.system(size: 24))
                        .foregroundStyle(.cyan)
                }

                if !state.answer.isEmpty {
                    Text(state.answer)
                        .font(.system(size: 22))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 800)
                }

                Text("Esc 또는 화면 클릭으로 닫기")
                    .foregroundStyle(.gray)
            }
            .padding(40)
        }
        .contentShape(Rectangle())
        .onTapGesture { onClose() }
    }
}
