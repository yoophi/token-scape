import TokenScopeCore

protocol UsageDashboardLoading: Sendable {
    func load(forceRefresh: Bool) async -> UsageDashboardSnapshot
}

struct LiveUsageLoader: UsageDashboardLoading, @unchecked Sendable {
    private let useCase: LoadUsageDashboardUseCase

    init(useCase: LoadUsageDashboardUseCase) {
        self.useCase = useCase
    }

    func load(forceRefresh: Bool) async -> UsageDashboardSnapshot {
        await useCase.execute(forceRefresh: forceRefresh)
    }
}
