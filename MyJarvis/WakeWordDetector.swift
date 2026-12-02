//
//  WakeWordDetector.swift
//  MyJarvis
//
//  Created by Sanghyeon Jung on 12/1/26.
//

import AVFoundation
import Speech
import os

@MainActor
final class WakeWordDetector {
    // 이 단어가 들리면 호출로 판단
    private let wakeWords = ["자비스", "jarvis"]
    // 이 말을 하면 창 닫고 대기로 돌아감
    private let exitPhrases = ["가봐", "돌아가", "그만", "됐어"]
    
    // 호출어를 들었을 때 실행할 동작 (밖에서 정해줌)
    var onDetected: (() -> Void)?
    // 질문 문장이 끝나면 실행할 동작 (밖에서 정해줌)
    var onCommand: ((String) -> Void)?
    // 종료 문구를 들었을 때 실행할 동작 (밖에서 정해줌)
    var onExit: (() -> Void)?
    // 마이크 소리 크기가 바뀔 때 (0~1, 밖에서 정해줌)
    var onLevel: ((Double) -> Void)?
    // 호출된 뒤 질문을 듣는 중인지
    var isCommandMode = false
    // 자비스가 말하는 중이면 true (그동안 마이크 소리를 인식에 안 넘김)
    var isMuted = false {
        didSet {
            let value = isMuted  // 메인 스레드에서 먼저 값을 꺼내 두고
            audioMuted.withLock { $0 = value }  // 꺼낸 값만 상자에 넣음
        }
    }
    // 오디오 스레드에서도 안전하게 읽을 수 있는 isMuted 복사본
    private let audioMuted = OSAllocatedUnfairLock(initialState: false)
    
    private let audioEngine = AVAudioEngine()
    private var analyzer: SpeechAnalyzer?
    private var inputContinuation: AsyncStream<AnalyzerInput>.Continuation?
    private var resultsTask: Task<Void, Never>?
    private var waitingForSentenceEnd = false
    // 말이 멈췄는지 재는 타이머
    private var silenceTask: Task<Void, Never>?
    // 이미 질문을 보낸 문장의 나머지 결과는 무시
    private var ignoreUntilSentenceEnd = false
    // 파형용 소리 크기 (부드럽게 만든 값)
    private var smoothedLevel: Double = 0
    // 마지막으로 말소리가 들린 시각
    private var lastVoiceAt = Date.distantPast
    // 아직 안 보낸 질문 (중간 결과)
    private var pendingCommand = ""
    
    // 듣기 시작
    func start() async throws {
        guard analyzer == nil else { return }  // 이미 듣는 중이면 무시
        
        // 1. 음성 인식 권한 요청
        let status = await Self.requestSpeechAuthorization()
        guard status == .authorized else { throw WakeWordError.notAuthorized }
        
        // 2. 한국어 받아쓰기 모듈 준비
        guard let locale = await SpeechTranscriber.supportedLocale(
            equivalentTo: Locale(identifier: "ko-KR")
        ) else {
            throw WakeWordError.unsupportedLanguage
        }
        let transcriber = SpeechTranscriber(
            locale: locale,
            transcriptionOptions: [],
            reportingOptions: [.volatileResults],
            attributeOptions: []
        )
        
        // 3. 한국어 모델이 맥에 없으면 다운로드 (처음 한 번만)
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
            try await request.downloadAndInstall()
        }
        
        // 4. 분석기 만들고 시작
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        guard let analyzerFormat = await SpeechAnalyzer.bestAvailableAudioFormat(
            compatibleWith: [transcriber]
        ) else {
            throw WakeWordError.audioFormat
        }
        try await analyzer.prepareToAnalyze(in: analyzerFormat)
        
        let (inputSequence, continuation) = AsyncStream.makeStream(of: AnalyzerInput.self)
        try await analyzer.start(inputSequence: inputSequence)
        self.analyzer = analyzer
        self.inputContinuation = continuation
        
        // 5. 받아쓴 결과를 계속 확인
        resultsTask = Task { [weak self] in
            do {
                for try await result in transcriber.results {
                    let text = String(result.text.characters)
                    self?.check(text, isFinal: result.isFinal)
                }
            } catch {
                print("받아쓰기 종료: ", error)
            }
        }
        
        // 6. 마이크 연결
        let inputNode = audioEngine.inputNode
        let micFormat = inputNode.outputFormat(forBus: 0)
        guard let converter = AVAudioConverter(from: micFormat, to: analyzerFormat) else {
            throw WakeWordError.audioFormat
        }
        inputNode.installTap(
            onBus: 0,
            bufferSize: 4096,
            format: micFormat,
            block: Self.makeTapBlock(
                converter: converter,
                format: analyzerFormat,
                continuation: continuation,
                muted: audioMuted,
                onLevel: { @Sendable [weak self] rms in
                    Task { @MainActor in self?.reportLevel(rms) }
                }
            )
        )
        audioEngine.prepare()
        try audioEngine.start()
        print("호출어 대기 시작")
    }
    
    // 듣기 멈춤
    func stop() async {
        audioEngine.stop()
        audioEngine.inputNode.removeTap(onBus: 0)
        inputContinuation?.finish()
        inputContinuation = nil
        try? await analyzer?.finalizeAndFinishThroughEndOfInput()
        analyzer = nil
        resultsTask?.cancel()
        resultsTask = nil
    }
    
    // 받아쓴 글자 처리
    private func check(_ text: String, isFinal: Bool) {
        // 말하는 중: 들리는 건 자비스 목소리니까 무시하고, 그 문장이 끝날 때까지 계속 무시
        if isMuted {
            silenceTask?.cancel()
            silenceTask = nil
            pendingCommand = ""
            waitingForSentenceEnd = false
            ignoreUntilSentenceEnd = !isFinal
            return
        }

        // 이미 질문을 보낸 문장이면, 그 문장이 끝날 때까지 무시
        if ignoreUntilSentenceEnd {
            if isFinal { ignoreUntilSentenceEnd = false }
            return
        }

        // 질문 모드
        if isCommandMode {
            // 호출어와 같은 문장이면 호출어 뒤쪽만 질문으로
            let command = waitingForSentenceEnd ? removeWakeWord(from: text) : text

            if isFinal {
                silenceTask?.cancel()
                silenceTask = nil
                pendingCommand = ""
                waitingForSentenceEnd = false
                sendCommand(command)
            } else {
                pendingCommand = command
                startSilenceWatch()
            }
            return
        }

        // 대기 모드: 호출어 찾기
        let normalized = text.lowercased().replacingOccurrences(of: " ", with: "")
        guard wakeWords.contains(where: { normalized.contains($0) }) else { return }

        print("호출어 감지:", text)
        isCommandMode = true
        onDetected?()

        if isFinal {
            sendCommand(removeWakeWord(from: text))
        } else {
            waitingForSentenceEnd = true
        }
    }

    // B. 말소리가 0.8초 동안 안 들리면 질문이 끝난 걸로 보고 보냄 (잡음은 말소리로 안 침)
    private func startSilenceWatch() {
        guard silenceTask == nil else { return }  // 이미 지켜보는 중이면 그대로
        lastVoiceAt = Date()  // 지켜보기 시작한 순간부터 최소 0.8초는 기다림
        silenceTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(150))
                guard let self, !Task.isCancelled else { return }

                if Date().timeIntervalSince(self.lastVoiceAt) > 0.8 {
                    self.silenceTask = nil
                    // 창이 이미 닫혔으면 보내지 않음
                    if self.isCommandMode, self.sendCommand(self.pendingCommand) {
                        self.waitingForSentenceEnd = false
                        self.ignoreUntilSentenceEnd = true
                    }
                    self.pendingCommand = ""
                    return
                }
            }
        }
    }

    // 정리한 문장이 종료 문구면 종료, 아니면 질문으로 넘김 (보냈으면 true)
    @discardableResult
    private func sendCommand(_ text: String) -> Bool {
        let command = text.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        guard !command.isEmpty else { return false }

        if isExitPhrase(command) {
            print("종료 문구:", command)
            isCommandMode = false
            onExit?()
            return true
        }

        print("질문:", command)
        onCommand?(command)
        return true
    }

    // 짧은 말 안에 종료 문구가 있으면 종료로 판단
    // ("이제 가봐" → 종료, "그만두는 방법 알려줘" → 질문)
    private func isExitPhrase(_ text: String) -> Bool {
        let normalized = text.replacingOccurrences(of: " ", with: "")
        guard normalized.count <= 6 else { return false }
        return exitPhrases.contains { normalized.contains($0) }
    }
    
    // 소리 세기(RMS)를 0~1로 바꿔서 알려주고, 말소리가 들린 시각을 기록
    private func reportLevel(_ rms: Float) {
        let db = 20 * log10(max(rms, 0.000_01))  // 데시벨로 변환
        // -45dB보다 작은 소리(잡음)는 0, -25dB 이상(말소리)이면 1
        let raw = Double(min(max((db + 45) / 20, 0), 1))

        if raw > 0, !isMuted {
            lastVoiceAt = Date()  // 잡음 기준선보다 큰 소리 = 말소리
        }

        // 화면 파형용: 갑자기 튀는 소리를 부드럽게
        smoothedLevel = smoothedLevel * 0.6 + raw * 0.4
        onLevel?(isMuted ? 0 : smoothedLevel)
    }

    // "자비스, 날씨 알려줘" → "날씨 알려줘" (호출어 뒤쪽만 남김)
    private func removeWakeWord(from text: String) -> String {
        for word in wakeWords {
            if let range = text.range(of: word, options: .caseInsensitive) {
                return String(text[range.upperBound...])
            }
        }
        return text
    }
    
    
    // 음성 인식 권한 요청 (시스템 스레드에서 답이 와서 따로 분리)
    nonisolated private static func requestSpeechAuthorization() async -> SFSpeechRecognizerAuthorizationStatus{
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status)
            }
        }
    }
    
    // 마이크 소리를 음성 인식용 형식으로 바꿔서 넘겨줌 (오디오 전용 스레드에서 실행)
    nonisolated private static func makeTapBlock(
        converter: AVAudioConverter,
        format: AVAudioFormat,
        continuation: AsyncStream<AnalyzerInput>.Continuation,
        muted: OSAllocatedUnfairLock<Bool>,
        onLevel: @escaping @Sendable (Float) -> Void
    ) -> AVAudioNodeTapBlock {
        return { buffer, _ in
            // 소리 크기 계산 (RMS: 소리 값들을 제곱해서 평균 낸 뒤 루트)
            if let samples = buffer.floatChannelData?[0] {
                let count = Int(buffer.frameLength)
                var sum: Float = 0
                for i in 0..<count { sum += samples[i] * samples[i] }
                onLevel(sqrt(sum / Float(max(count, 1))))
            }
            
            // 자비스가 말하는 중이면 음성 인식에 안 넘김
            if muted.withLock({ $0 }) { return }

            // 음성 인식용 형식으로 변환해서 넘기기 (기존 그대로)
            let ratio = format.sampleRate / buffer.format.sampleRate
            let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 1
            guard let converted = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return }

            var consumed = false
            var error: NSError?
            converter.convert(to: converted, error: &error) { _, outStatus in
                if consumed {
                    outStatus.pointee = .noDataNow
                    return nil
                }
                consumed = true
                outStatus.pointee = .haveData
                return buffer
            }

            if error == nil, converted.frameLength > 0 {
                continuation.yield(AnalyzerInput(buffer: converted))
            }
        }
    }
}

enum WakeWordError: Error {
    case notAuthorized
    case unsupportedLanguage
    case audioFormat
}
