import Foundation

enum LLMParsingError: Error, Equatable {
    case emptyResponse
    case missingContent
}

enum LLMParsing {
    static func chatCompletionsURL(baseURL: String) -> URL? {
        let trimmed = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let normalized = trimmed.hasSuffix("/") ? String(trimmed.dropLast()) : trimmed
        if normalized.hasSuffix("/chat/completions") {
            return URL(string: normalized)
        }
        return URL(string: normalized + "/chat/completions")
    }

    static func messageContent(from data: Data) throws -> String {
        guard !data.isEmpty else { throw LLMParsingError.emptyResponse }
        let object = try JSONSerialization.jsonObject(with: data)
        guard
            let root = object as? [String: Any],
            let choices = root["choices"] as? [[String: Any]],
            let first = choices.first,
            let message = first["message"] as? [String: Any]
        else {
            throw LLMParsingError.missingContent
        }
        if let content = message["content"] as? String {
            let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { throw LLMParsingError.missingContent }
            return trimmed
        }
        throw LLMParsingError.missingContent
    }
}
