import Foundation

public protocol CodexUsageReading {
    func latestSnapshot() async throws -> UsageSnapshot
}

public protocol ClaudeUsageReading {
    func snapshot(now: Date, forceRefresh: Bool) async throws -> ClaudeUsageSnapshot
}

public protocol DateProviding {
    var now: Date { get }
}

public struct SystemClock: DateProviding {
    public init() {}

    public var now: Date {
        Date()
    }
}
