import Foundation

public final class LocalCodexUsageLogAdapter: CodexUsageReading {
    private let fileManager: FileManager
    private let sessionsDirectory: URL
    private let maxFilesToScan: Int
    private let parser: CodexJSONLParser

    public init(
        codexHome: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex"),
        fileManager: FileManager = .default,
        maxFilesToScan: Int = 200,
        parser: CodexJSONLParser = CodexJSONLParser()
    ) {
        self.fileManager = fileManager
        self.sessionsDirectory = codexHome.appendingPathComponent("sessions")
        self.maxFilesToScan = maxFilesToScan
        self.parser = parser
    }

    public func latestSnapshot() throws -> UsageSnapshot {
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: sessionsDirectory.path, isDirectory: &isDirectory),
              isDirectory.boolValue
        else {
            throw UsageReadError.sessionsDirectoryNotFound(sessionsDirectory.path)
        }

        let candidates = try sessionFiles()
        for file in candidates.prefix(maxFilesToScan) {
            if let snapshot = try snapshot(from: file) {
                return snapshot
            }
        }

        throw UsageReadError.noRateLimitEventsFound(sessionsDirectory.path)
    }

    public func snapshot(from file: URL) throws -> UsageSnapshot? {
        let content = try String(contentsOf: file, encoding: .utf8)
        return parser.parse(content, sourcePath: file.path)
    }

    private func sessionFiles() throws -> [URL] {
        guard let enumerator = fileManager.enumerator(
            at: sessionsDirectory,
            includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        var files: [URL] = []
        for case let url as URL in enumerator where url.pathExtension == "jsonl" {
            let values = try url.resourceValues(forKeys: [.isRegularFileKey])
            if values.isRegularFile == true {
                files.append(url)
            }
        }

        return files.sorted { lhs, rhs in
            modificationDate(lhs) > modificationDate(rhs)
        }
    }

    private func modificationDate(_ url: URL) -> Date {
        (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
    }

}
