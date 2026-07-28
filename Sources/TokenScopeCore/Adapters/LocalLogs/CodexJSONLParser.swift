import Foundation

public struct CodexJSONLParser {
    private let decoder = JSONDecoder()

    public init() {}

    public func parse(_ text: String, sourcePath: String = "<memory>") -> UsageSnapshot? {
        for rawLine in text.split(whereSeparator: \.isNewline).reversed() {
            guard rawLine.contains("rate_limits"),
                  let data = String(rawLine).data(using: .utf8),
                  let line = try? decoder.decode(CodexLogLine.self, from: data),
                  let rateLimits = line.payload?.rateLimits
            else {
                continue
            }

            return UsageSnapshot(
                planType: rateLimits.planType,
                primary: rateLimits.primary?.snapshotLimit,
                secondary: rateLimits.secondary?.snapshotLimit,
                totalTokenUsage: line.payload?.info?.totalTokenUsage?.snapshotTokenUsage,
                lastTokenUsage: line.payload?.info?.lastTokenUsage?.snapshotTokenUsage,
                sourcePath: sourcePath,
                eventTimestamp: Self.parseDate(line.timestamp)
            )
        }

        return nil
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

private struct CodexLogLine: Decodable {
    let timestamp: String?
    let payload: Payload?

    struct Payload: Decodable {
        let rateLimits: RateLimits?
        let info: Info?

        enum CodingKeys: String, CodingKey {
            case rateLimits = "rate_limits"
            case info
        }
    }

    struct Info: Decodable {
        let totalTokenUsage: TokenUsage?
        let lastTokenUsage: TokenUsage?

        enum CodingKeys: String, CodingKey {
            case totalTokenUsage = "total_token_usage"
            case lastTokenUsage = "last_token_usage"
        }
    }

    struct RateLimits: Decodable {
        let planType: String?
        let primary: Limit?
        let secondary: Limit?

        enum CodingKeys: String, CodingKey {
            case planType = "plan_type"
            case primary
            case secondary
        }
    }

    struct Limit: Decodable {
        let usedPercent: FlexibleDouble?
        let windowMinutes: FlexibleDouble?
        let resetsAt: FlexibleDouble?

        enum CodingKeys: String, CodingKey {
            case usedPercent = "used_percent"
            case windowMinutes = "window_minutes"
            case resetsAt = "resets_at"
        }

        var snapshotLimit: UsageSnapshot.Limit? {
            guard let usedPercent = usedPercent?.value else {
                return nil
            }

            return UsageSnapshot.Limit(
                usedPercent: usedPercent,
                windowMinutes: windowMinutes.map { Int($0.value) },
                resetsAt: resetsAt.map { Date(timeIntervalSince1970: $0.value) }
            )
        }
    }

    struct TokenUsage: Decodable {
        let inputTokens: FlexibleDouble?
        let cachedInputTokens: FlexibleDouble?
        let outputTokens: FlexibleDouble?
        let reasoningOutputTokens: FlexibleDouble?
        let totalTokens: FlexibleDouble?

        enum CodingKeys: String, CodingKey {
            case inputTokens = "input_tokens"
            case cachedInputTokens = "cached_input_tokens"
            case outputTokens = "output_tokens"
            case reasoningOutputTokens = "reasoning_output_tokens"
            case totalTokens = "total_tokens"
        }

        var snapshotTokenUsage: UsageSnapshot.TokenUsage? {
            guard let totalTokens = totalTokens?.value else {
                return nil
            }

            return UsageSnapshot.TokenUsage(
                inputTokens: Int(inputTokens?.value ?? 0),
                cachedInputTokens: Int(cachedInputTokens?.value ?? 0),
                outputTokens: Int(outputTokens?.value ?? 0),
                reasoningOutputTokens: Int(reasoningOutputTokens?.value ?? 0),
                totalTokens: Int(totalTokens)
            )
        }
    }
}

private struct FlexibleDouble: Decodable {
    let value: Double

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()

        if let value = try? container.decode(Double.self) {
            self.value = value
            return
        }

        if let value = try? container.decode(Int.self) {
            self.value = Double(value)
            return
        }

        if let text = try? container.decode(String.self), let value = Double(text) {
            self.value = value
            return
        }

        throw DecodingError.typeMismatch(
            Double.self,
            DecodingError.Context(codingPath: decoder.codingPath, debugDescription: "Expected numeric value")
        )
    }
}
