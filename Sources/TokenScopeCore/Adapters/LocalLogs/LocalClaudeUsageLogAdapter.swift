import Foundation

public final class LocalClaudeUsageLogAdapter: ClaudeUsageReading {
    private let fileManager: FileManager
    private let projectsDirectory: URL
    private let oauthReader: ClaudeOAuthUsageReader
    private let usageLimitsReader: ClaudeUsageLimitsCacheReader
    private let statuslineReader: ClaudeStatuslineCacheReader
    private let parser: ClaudeJSONLParser

    public init(
        claudeHome: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude"),
        fileManager: FileManager = .default,
        parser: ClaudeJSONLParser = ClaudeJSONLParser()
    ) {
        self.fileManager = fileManager
        self.projectsDirectory = claudeHome.appendingPathComponent("projects")
        self.oauthReader = ClaudeOAuthUsageReader(claudeHome: claudeHome, fileManager: fileManager)
        self.usageLimitsReader = ClaudeUsageLimitsCacheReader(claudeHome: claudeHome, fileManager: fileManager)
        self.statuslineReader = ClaudeStatuslineCacheReader(claudeHome: claudeHome, fileManager: fileManager)
        self.parser = parser
    }

    public func snapshot(now: Date = Date(), forceRefresh: Bool = false) throws -> ClaudeUsageSnapshot {
        let oauthResult = oauthReader.loadWithStatus(now: now, forceRefresh: forceRefresh)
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

        return parser.parse(content)
    }
}
