//
//  SpeechSpeaker.swift
//  MyJarvis
//
//  Created by Sanghyeon Jung on 12/2/26.
//

import AVFoundation

// 답변을 문장 단위로 끊어서 목소리로 읽어주는 역할
@MainActor
final class SpeechSpeaker: NSObject, AVSpeechSynthesizerDelegate {
    var onStart: (() -> Void)?   // 말하기 시작할 때
    var onFinish: (() -> Void)?  // 다 말했을 때

    private let synthesizer = AVSpeechSynthesizer()
    // 맥에 설치된 한국어 목소리 중 가장 품질 좋은 것
    private let voice = AVSpeechSynthesisVoice.speechVoices()
        .filter { $0.language == "ko-KR" }
        .max { $0.quality.rawValue < $1.quality.rawValue }
        ?? AVSpeechSynthesisVoice(language: "ko-KR")

    private var buffer = ""        // 아직 문장이 안 끝난 글자
    private var pendingCount = 0   // 읽을 차례를 기다리는 문장 수

    var isSpeaking: Bool { pendingCount > 0 }

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    // 답 조각을 받아서, 문장이 끝났으면 바로 읽기
    func append(_ text: String) {
        buffer += text
        while let end = nextSentenceEnd() {
            let sentence = String(buffer[...end])
            buffer = String(buffer[buffer.index(after: end)...])
            speak(sentence)
        }
    }

    // 답이 다 왔을 때 남은 글자 읽기
    func finish() {
        speak(buffer)
        buffer = ""
    }

    // 즉시 멈추기
    func stop() {
        buffer = ""
        let wasSpeaking = isSpeaking
        pendingCount = 0
        synthesizer.stopSpeaking(at: .immediate)
        if wasSpeaking { onFinish?() }
    }

    private func speak(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let utterance = AVSpeechUtterance(string: trimmed)
        utterance.voice = voice
        if pendingCount == 0 { onStart?() }
        pendingCount += 1
        synthesizer.speak(utterance)
    }

    // 문장 끝 위치 찾기 (! ? 줄바꿈, 또는 뒤에 공백이 오는 마침표. "3.5" 같은 숫자는 안 끊음)
    private func nextSentenceEnd() -> String.Index? {
        var index = buffer.startIndex
        while index < buffer.endIndex {
            let char = buffer[index]
            let next = buffer.index(after: index)
            if "!?\n".contains(char) { return index }
            if char == ".", next < buffer.endIndex, buffer[next].isWhitespace { return index }
            index = next
        }
        return nil
    }

    // 문장 하나 다 읽었을 때 (시스템이 호출)
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.utteranceEnded() }
    }

    private func utteranceEnded() {
        guard pendingCount > 0 else { return }
        pendingCount -= 1
        if pendingCount == 0 { onFinish?() }
    }
}
