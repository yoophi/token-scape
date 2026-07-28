import Foundation

public struct ClaudeJSONLParser {
    private let decoder = JSONDecoder()
    private let idProvider: () -> String

    public init(idProvider: @escaping () -> String = { UUID().uuidString }) {
        self.idProvider = idProvider
    }

    public func parse(_ text: String) -> [ClaudeUsageEntry] {
        text.split(whereSeparator: \.isNewline).compactMap { rawLine in
            guard let data = String(rawLine).data(using: .utf8),
                  let line = try? decoder.decode(ClaudeLogLine.self, from: data),
                  line.type == "assistant",
                  let usage = line.message?.usage,
                  let timestamp = Self.parseDate(line.timestamp)
            else {
                return nil
            }

            let input = usage.inputTokens?.value ?? 0
            let output = usage.outputTokens?.value ?? 0
            let cacheCreate = usage.cacheCreationInputTokens?.value ?? 0
            let cacheRead = usage.cacheReadInputTokens?.value ?? 0

            guard input + output + cacheCreate + cacheRead > 0 else {
                return nil
            }

            let uuid = line.uuid ?? idProvider()
            let messageId = line.message?.id ?? ""
            let dedupeKey = messageId.isEmpty ? uuid : "\(messageId):\(uuid)"

            return ClaudeUsageEntry(
                id: dedupeKey,
                timestamp: timestamp,
                model: line.message?.model ?? "unknown",
                inputTokens: input,
                outputTokens: output,
                cacheCreationTokens: cacheCreate,
                cacheReadTokens: cacheRead
            )
        }
    }

    private static func parseDate(_ value: String?) -> Date? {
        guard let value else {
            return nil
        }

        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: value) {
            return date
        }

        let basic = ISO8601DateFormatter()
        basic.formatOptions = [.withInternetDateTime]
        return basic.date(from: value)
    }
}

private struct ClaudeLogLine: Decodable {
    let type: String?
    let timestamp: String?
    let uuid: String?
    let message: Message?

    struct Message: Decodable {
        let id: String?
        let model: String?
        let usage: Usage?
    }

    struct Usage: Decodable {
        let inputTokens: FlexibleInt?
        let outputTokens: FlexibleInt?
        let cacheCreationInputTokens: FlexibleInt?
        let cacheReadInputTokens: FlexibleInt?

        enum CodingKeys: String, CodingKey {
            case inputTokens = "input_tokens"
            case outputTokens = "output_tokens"
            case cacheCreationInputTokens = "cache_creation_input_tokens"
            case cacheReadInputTokens = "cache_read_input_tokens"
        }
    }
}

private struct FlexibleInt: Decodable {
    let value: Int

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()

        if let value = try? container.decode(Int.self) {
            self.value = value
            return
        }

        if let value = try? container.decode(Double.self) {
            self.value = Int(value)
            return
        }

        if let text = try? container.decode(String.self), let value = Int(text) {
            self.value = value
            return
        }

        throw DecodingError.typeMismatch(
            Int.self,
            DecodingError.Context(codingPath: decoder.codingPath, debugDescription: "Expected integer value")
        )
    }
}
