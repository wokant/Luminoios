import Foundation

nonisolated protocol StudentDashboardOfflineCache: Sendable {
    func isOfflineSession() async -> Bool
    func read(filters: [String: String], matching hint: PortalContext) async -> StudentDashboard?
    func save(
        response: ApiStudentDashboardResponseDto,
        filters: [String: String],
        grant: OfflineGrantReceipt,
        matching hint: PortalContext
    ) async -> Date?
    func onlineResponseSucceeded(matching hint: PortalContext) async
    func handleAuthorizationFailure(statusCode: Int, filters: [String: String], matching hint: PortalContext) async
}

nonisolated struct RuntimeStudentDashboardOfflineCache: StudentDashboardOfflineCache {
    func isOfflineSession() async -> Bool {
        await OfflinePersistenceRuntime.isOfflineSession
    }

    func read(filters: [String: String], matching hint: PortalContext) async -> StudentDashboard? {
        guard let snapshot = try? await OfflinePersistenceRuntime.read(
            module: .dashboard,
            filters: filters,
            matching: hint
        ) else { return nil }
#if DEBUG
        let freshnessClock: any OfflineMonotonicClock = ProcessInfo.processInfo.arguments.contains("--ui-test-stale-dashboard-clock")
            ? StaleDashboardUITestMonotonicClock()
            : SystemOfflineMonotonicClock()
#else
        let freshnessClock = SystemOfflineMonotonicClock()
#endif
        return try? OfflineDashboardCodec.decode(
            snapshot.payload,
            downloadedAt: snapshot.downloadedAt,
            isFresh: snapshot.isFresh(using: freshnessClock)
        )
    }

    func save(
        response: ApiStudentDashboardResponseDto,
        filters: [String: String],
        grant: OfflineGrantReceipt,
        matching hint: PortalContext
    ) async -> Date? {
        guard let payload = try? OfflineDashboardCodec.encode(response, filters: filters),
              await OfflinePersistenceRuntime.saveAuthorizedSnapshot(
                module: .dashboard,
                payload: payload,
                grant: grant,
                filters: filters,
                matching: hint
              ) else { return nil }
        return Date()
    }

    func onlineResponseSucceeded(matching hint: PortalContext) async {
        await OfflinePersistenceRuntime.onlineResponseSucceeded(matching: hint)
    }

    func handleAuthorizationFailure(statusCode: Int, filters: [String: String], matching hint: PortalContext) async {
        await OfflinePersistenceRuntime.handleAuthorizationFailure(
            statusCode: statusCode,
            module: .dashboard,
            filters: filters,
            matching: hint
        )
    }
}
