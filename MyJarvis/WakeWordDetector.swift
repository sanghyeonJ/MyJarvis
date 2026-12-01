//
//  WakeWordDetector.swift
//  MyJarvis
//
//  Created by Sanghyeon Jung on 12/1/26.
//

import AVFoundation
import Speech

@MainActor
final class WakeWordDetector {
    // 이 단어가 들리면 호출로 판단
    private let wakeWords = ["자비스", "jarvis"]
    
    // 호출어를 들었을 때 실행할 동작 (밖에서 정해줌)
    var onDetected: (() -> Void)?
    // 질문 문장이 끝나면 실행할 동작 (밖에서 정해줌)
    var onCommand: ((String) -> Void)?
    // 호출된 뒤 질문을 듣는 중인지
    var isCommandMode = false
    
    private let audioEngine = AVAudioEngine()
    private var analyzer: SpeechAnalyzer?
    private var inputContinuation: AsyncStream<AnalyzerInput>.Continuation?
    private var resultsTask: Task<Void, Never>?
    private var waitingForSentenceEnd = false
    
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
            block: Self.makeTapBlock(converter: converter, format: analyzerFormat, continuation: continuation)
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
        // 호출어를 들은 그 문장이 끝날 때: 호출어 뒤에 붙은 말을 질문으로
        if waitingForSentenceEnd {
            if isFinal {
                waitingForSentenceEnd = false
                sendCommand(removeWakeWord(from: text))
            }
            return
        }

        // 질문 모드: 문장이 끝나면 통째로 질문으로
        if isCommandMode {
            if isFinal {
                sendCommand(text)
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

    // 앞뒤 공백, 쉼표, 마침표를 정리하고 비어 있지 않으면 질문으로 넘김
    private func sendCommand(_ text: String) {
        let command = text.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        guard !command.isEmpty else { return }
        print("질문:", command)
        onCommand?(command)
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
        continuation: AsyncStream<AnalyzerInput>.Continuation
    ) -> AVAudioNodeTapBlock {
        return { buffer, _ in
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
