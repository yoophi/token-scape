import Foundation

public final class LocalClaudeUsageLogAdapter: ClaudeUsageReading {
    private let fileManager: FileManager
    private let projectsDirectory: URL
    private let oauthReader: ClaudeOAuthUsageReader
    private let usageLimitsReader: ClaudeUsageLimitsCacheReader
    private let statuslineReader: ClaudeStatuslineCacheReader
    private let isOAuthUsageEnabled: () -> Bool

    public init(
        claudeHome: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude"),
        fileManager: FileManager = .default,
        isOAuthUsageEnabled: @escaping () -> Bool = { false }
    ) {
        self.fileManager = fileManager
        self.projectsDirectory = claudeHome.appendingPathComponent("projects")
        self.oauthReader = ClaudeOAuthUsageReader(claudeHome: claudeHome, fileManager: fileManager)
        self.usageLimitsReader = ClaudeUsageLimitsCacheReader(claudeHome: claudeHome, fileManager: fileManager)
        self.statuslineReader = ClaudeStatuslineCacheReader(claudeHome: claudeHome, fileManager: fileManager)
        self.isOAuthUsageEnabled = isOAuthUsageEnabled
    }

    public func snapshot(now: Date = Date(), forceRefresh: Bool = false) throws -> ClaudeUsageSnapshot {
        let oauthResult = isOAuthUsageEnabled()
            ? oauthReader.loadWithStatus(now: now, forceRefresh: forceRefresh)
            : ClaudeOAuthUsageLoadResult(limits: nil, statusMessage: nil)
        let usageLimits = oauthResult.limits ?? statuslineReader.load(now: now) ?? usageLimitsReader.load()
        let entries: [ClaudeUsageEntry]
        do {
            entries = try loadEntries()
        } catch {
            guard usageLimits != nil else {
                throw error
            }

            entries = []
        }

        return ClaudeUsageSnapshot(
            fiveHourBlock: ClaudeUsageBlockComputer.currentBlock(entries: entries, window: 5 * 3600, now: now),
            weeklyBlock: ClaudeUsageBlockComputer.currentBlock(entries: entries, window: 7 * 24 * 3600, now: now),
            usageLimits: usageLimits,
            statusMessage: oauthResult.statusMessage,
            entryCount: entries.count,
            sourcePath: projectsDirectory.path
        )
    }

    public func loadEntries() throws -> [ClaudeUsageEntry] {
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: projectsDirectory.path, isDirectory: &isDirectory),
              isDirectory.boolValue
        else {
            throw ClaudeUsageReadError.projectsDirectoryNotFound(projectsDirectory.path)
        }

        var seen = Set<String>()
        var entries: [ClaudeUsageEntry] = []

        guard let enumerator = fileManager.enumerator(
            at: projectsDirectory,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        for case let url as URL in enumerator where url.pathExtension == "jsonl" {
            for entry in parseFile(url) where seen.insert(entry.id).inserted {
                entries.append(entry)
            }
        }

        entries.sort { $0.timestamp < $1.timestamp }
        return entries
    }

    public func parseFile(_ url: URL) -> [ClaudeUsageEntry] {
        guard let content = try? String(contentsOf: url, encoding: .utf8) else {
            return []
        }

        var entries: [ClaudeUsageEntry] = []
        for rawLine in content.split(whereSeparator: \.isNewline) {
            guard let lineData = String(rawLine).data(using: .utf8),
                  let json = try? JSONSerialization.jsonObject(with: lineData) as? [String: Any],
                  (json["type"] as? String) == "assistant",
                  let message = json["message"] as? [String: Any],
                  let usage = message["usage"] as? [String: Any],
                  let timestampString = json["timestamp"] as? String,
                  let timestamp = parseDate(timestampString)
            else {
                continue
            }

            let input = int(usage["input_tokens"])
            let output = int(usage["output_tokens"])
            let cacheCreate = int(usage["cache_creation_input_tokens"])
            let cacheRead = int(usage["cache_read_input_tokens"])

            guard input + output + cacheCreate + cacheRead > 0 else {
                continue
            }

            let uuid = (json["uuid"] as? String) ?? UUID().uuidString
            let messageId = (message["id"] as? String) ?? ""
            let dedupeKey = messageId.isEmpty ? uuid : "\(messageId):\(uuid)"

            entries.append(ClaudeUsageEntry(
                id: dedupeKey,
                timestamp: timestamp,
                model: (message["model"] as? String) ?? "unknown",
                inputTokens: input,
                outputTokens: output,
                cacheCreationTokens: cacheCreate,
                cacheReadTokens: cacheRead
            ))
        }

        return entries
    }

    private func int(_ value: Any?) -> Int {
        switch value {
        case let value as Int:
            return value
        case let value as Double:
            return Int(value)
        case let value as NSNumber:
            return value.intValue
        case let value as String:
            return Int(value) ?? 0
        default:
            return 0
        }
    }

    private func parseDate(_ value: String) -> Date? {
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
