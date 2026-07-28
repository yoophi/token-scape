import TokenScopeCore
import Foundation

@MainActor
final class UsageStore: ObservableObject {
    @Published private(set) var codexState: LoadableState<UsageSnapshot> = .idle
    @Published private(set) var claudeState: LoadableState<ClaudeUsageSnapshot> = .idle
    @Published private(set) var claudeStatusMessage: String?
    @Published private(set) var lastRefresh: Date = .distantPast
    @Published private(set) var isLoading = false
    @Published private(set) var nextAutoRefreshAt: Date?
    @Published var now = Date()
    @Published var viewMode: UsageViewMode = .simple {
        didSet {
            preferencesStore.saveViewMode(viewMode)
            onViewModeChange?(viewMode)
        }
    }
    @Published var isAutoRefreshEnabled = true {
        didSet {
            preferencesStore.saveAutoRefreshEnabled(isAutoRefreshEnabled)
            configureRefreshTimer()
        }
    }
    @Published var autoRefreshInterval: AutoRefreshInterval = .oneMinute {
        didSet {
            preferencesStore.saveAutoRefreshInterval(autoRefreshInterval)
            configureRefreshTimer()
        }
    }
    @Published var isAlwaysOnTop = false {
        didSet {
            preferencesStore.saveAlwaysOnTop(isAlwaysOnTop)
            onAlwaysOnTopChange?(isAlwaysOnTop)
        }
    }

    private let loader: any UsageDashboardLoading
    private let scheduler: any RefreshScheduling
    private let preferencesStore: UserPreferencesStore
    var onCodexChange: ((UsageSnapshot?) -> Void)?
    var onClaudeChange: ((ClaudeUsageSnapshot?) -> Void)?
    var onAlwaysOnTopChange: ((Bool) -> Void)?
    var onViewModeChange: ((UsageViewMode) -> Void)?

    var codexSnapshot: UsageSnapshot? {
        codexState.value
    }

    var codexError: String? {
        codexState.errorMessage
    }

    var claudeSnapshot: ClaudeUsageSnapshot? {
        claudeState.value
    }

    var claudeError: String? {
        claudeState.errorMessage
    }

    var autoRefreshOption: AutoRefreshOption {
        get {
            AutoRefreshOption(isEnabled: isAutoRefreshEnabled, interval: autoRefreshInterval)
        }
        set {
            switch newValue {
            case .oneMinute:
                autoRefreshInterval = .oneMinute
                isAutoRefreshEnabled = true
            case .fiveMinutes:
                autoRefreshInterval = .fiveMinutes
                isAutoRefreshEnabled = true
            case .off:
                isAutoRefreshEnabled = false
            }
        }
    }

    init(
        loader: any UsageDashboardLoading,
        scheduler: any RefreshScheduling,
        preferencesStore: UserPreferencesStore = UserPreferencesStore()
    ) {
        self.loader = loader
        self.scheduler = scheduler
        self.preferencesStore = preferencesStore
        let preferences = preferencesStore.load()
        viewMode = preferences.viewMode
        isAutoRefreshEnabled = preferences.isAutoRefreshEnabled
        autoRefreshInterval = preferences.autoRefreshInterval
        isAlwaysOnTop = preferences.isAlwaysOnTop

        refresh()
        scheduler.startTick { [weak self] in
            self?.now = Date()
        }
        configureRefreshTimer()
    }

    func refresh(forceRefresh: Bool = false) {
        guard !isLoading else {
            return
        }

        isLoading = true
        let loader = self.loader
        Task.detached(priority: .userInitiated) {
            let combined = loader.load(forceRefresh: forceRefresh)
            await MainActor.run {
                self.apply(combined)
            }
        }
    }

    private func apply(_ combined: UsageDashboardSnapshot) {
        codexState = codexState.applying(combined.codex, at: combined.loadedAt)
        claudeState = claudeState.applying(combined.claude, at: combined.loadedAt)
        claudeStatusMessage = claudeSnapshot?.statusMessage ?? claudeError
        lastRefresh = combined.loadedAt
        isLoading = false
        scheduleNextAutoRefresh()
        onCodexChange?(codexSnapshot)
        onClaudeChange?(claudeSnapshot)
    }

    private func configureRefreshTimer() {
        scheduler.cancelRefresh()
        nextAutoRefreshAt = nil

        guard isAutoRefreshEnabled else {
            return
        }

        scheduleNextAutoRefresh()
    }

    private func scheduleNextAutoRefresh() {
        scheduler.cancelRefresh()

        guard isAutoRefreshEnabled else {
            nextAutoRefreshAt = nil
            return
        }

        let interval = autoRefreshInterval.rawValue
        nextAutoRefreshAt = Date().addingTimeInterval(interval)
        scheduler.scheduleRefresh(after: interval) { [weak self] in
            self?.refresh()
        }
    }
}
