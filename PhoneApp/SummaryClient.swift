import Foundation

struct SummarySettings: Equatable {
    var baseURL: String
    var model: String
    var apiKey: String
}

enum SummaryClientError: LocalizedError {
    case missingKey
    case badURL
    case http(Int, String)

    var errorDescription: String? {
        switch self {
        case .missingKey:
            return "还没有填写大模型 API Key。"
        case .badURL:
            return "大模型地址无效。"
        case .http(let code, let body):
            return "大模型返回 \(code)：\(body)"
        }
    }
}

enum SummaryClient {
    static func complete(prompt: String, settings: SummarySettings) async throws -> String {
        guard !settings.apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw SummaryClientError.missingKey
        }
        guard let url = LLMParsing.chatCompletionsURL(baseURL: settings.baseURL) else {
            throw SummaryClientError.badURL
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(settings.apiKey)", forHTTPHeaderField: AuthorizationHeader.name)
        let body: [String: Any] = [
            "model": settings.model,
            "temperature": 0.2,
            "messages": [
                ["role": "system", "content": "你是一个谨慎的中文记录助手。"],
                ["role": "user", "content": prompt],
            ],
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            let snippet = String(data: data, encoding: .utf8) ?? ""
            throw SummaryClientError.http(status, String(snippet.prefix(240)))
        }
        return try LLMParsing.messageContent(from: data)
    }
}

private enum AuthorizationHeader {
    static let name = "Authorization"
}
