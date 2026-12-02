//
//  ClaudeClient.swift
//  MyJarvis
//
//  Created by Sanghyeon Jung on 12/2/26.
//

import Foundation

// Claude API에 질문을 보내고 답을 조금씩(스트리밍) 받아오는 역할
@MainActor
final class ClaudeClient {
    private let model = "claude-haiku-5-5"
    private let systemPrompt = """
    너는 맥에서 동작하는 음성 비서 '자비스'야. 답변은 소리로 읽히니까 한국어로 1~3문장 이내로 짧고 간단하고 자연스럽게 말해. \
    이전 답변에 대한 수정 및 정정은 요청했을때만 해. \
    마크다운, 목록, 이모지, 코드 블록은 쓰지 마. \
    날씨, 뉴스, 환율처럼 최신 정보가 필요한 질문은 웹 검색으로 확인하고 답해. 출처나 링크는 말하지 마.
    """
    private let maxTurns = 6  // 기억할 최근 대화 수 (질문 + 답 한 쌍 = 1)
    private var history: [[String: String]] = []

    // 질문을 보내고, 답 조각이 올 때마다 하나씩 흘려보냄
    func ask(_ question: String) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    guard let apiKey = KeychainStore.load(.anthropicAPIKey) else {
                        throw ClaudeError.missingAPIKey
                    }

                    var messages = history
                    messages.append(["role": "user", "content": question])
                    let request = try makeRequest(apiKey: apiKey, messages: messages)

                    let (bytes, response) = try await URLSession.shared.bytes(for: request)
                    guard let http = response as? HTTPURLResponse else {
                        throw ClaudeError.invalidResponse
                    }

                    // 실패 응답이면 에러 내용 읽어서 던지기
                    guard http.statusCode == 200 else {
                        var body = ""
                        for try await line in bytes.lines { body += line }
                        throw ClaudeError.server(status: http.statusCode, message: Self.errorMessage(from: body))
                    }

                    // 한 줄씩 오는 스트리밍 이벤트 읽기
                    var answer = ""
                    for try await line in bytes.lines {
                        guard line.hasPrefix("data: ") else { continue }
                        let json = Data(line.dropFirst(6).utf8)
                        guard let event = try? JSONDecoder().decode(StreamEvent.self, from: json) else { continue }

                        if event.type == "content_block_delta",
                           event.delta?.type == "text_delta",
                           let text = event.delta?.text {
                            answer += text
                            continuation.yield(text)
                        } else if event.type == "error" {
                            throw ClaudeError.server(status: 0, message: event.error?.message ?? "알 수 없는 오류")
                        }
                    }

                    remember(question: question, answer: answer)
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    // 대화 기억 지우기
    func clearHistory() {
        history.removeAll()
    }

    // 질문과 답을 기억하고, 오래된 건 버림
    private func remember(question: String, answer: String) {
        guard !answer.isEmpty else { return }
        history.append(["role": "user", "content": question])
        history.append(["role": "assistant", "content": answer])

        let maxMessages = maxTurns * 2
        if history.count > maxMessages {
            history.removeFirst(history.count - maxMessages)
        }
    }

    // API 요청 만들기
    private func makeRequest(apiKey: String, messages: [[String: String]]) throws -> URLRequest {
        var request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")

        // 지금 날짜와 시간 (예: 2026년 12월 2일 수요일 오후 12시 50분)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ko_KR")
        formatter.dateFormat = "yyyy년 M월 d일 EEEE a h시 m분"
        let now = formatter.string(from: Date())

        // 웹 검색 도구 (질문 한 번에 최대 2번까지만 검색)
        let webSearch: [String: Any] = [
            "type": "web_search_20250305",
            "name": "web_search",
            "max_uses": 2,
            "user_location": [
                "type": "approximate",
                "country": Locale.current.region?.identifier ?? "KR",
                "timezone": TimeZone.current.identifier
            ]
        ]

        let body: [String: Any] = [
            "model": model,
            "max_tokens": 1024,
            "stream": true,
            "system": systemPrompt + "\n지금은 \(now)이야.",
            "output_config": ["effort": "low"],
            "tools": [webSearch],
            "messages": messages
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }

    // 에러 응답에서 메시지만 꺼내기
    private static func errorMessage(from body: String) -> String {
        guard let data = body.data(using: .utf8),
              let decoded = try? JSONDecoder().decode(ErrorResponse.self, from: data) else {
            return body
        }
        return decoded.error.message
    }
}

// 스트리밍 이벤트 중 우리가 쓰는 부분만
nonisolated private struct StreamEvent: Decodable {
    let type: String
    let delta: Delta?
    let error: APIErrorBody?

    struct Delta: Decodable {
        let type: String?
        let text: String?
    }
}

nonisolated private struct APIErrorBody: Decodable {
    let message: String
}

nonisolated private struct ErrorResponse: Decodable {
    let error: APIErrorBody
}

nonisolated enum ClaudeError: LocalizedError {
    case missingAPIKey
    case invalidResponse
    case server(status: Int, message: String)

    var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            return "설정에서 Anthropic API 키를 먼저 저장해 주세요."
        case .invalidResponse:
            return "서버 응답을 이해하지 못했어요."
        case .server(let status, let message):
            if status == 401 { return "API 키가 올바르지 않아요." }
            if message.contains("credit balance") { return "크레딧이 부족해요. Console에서 충전해 주세요." }
            return "오류가 났어요 (\(status)): \(message)"
        }
    }
}
