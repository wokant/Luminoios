import Foundation

/// Narrow repository boundary for encrypted Grades snapshots. The production
/// implementation delegates every authorization and persistence decision to the
/// shared offline runtime; tests can exercise repository fallback without Keychain.
nonisolated protocol StudentGradesOfflineCache: Sendable {
    func isOfflineSession() async -> Bool
    func read(filters: [String: String], matching hint: PortalContext) async -> StudentGrades?
    func onlineResponseSucceeded(matching hint: PortalContext) async
    func save(
        response: ApiStudentGradesResponseDto,
        filters: [String: String],
        grant: OfflineGrantReceipt,
        matching hint: PortalContext
    ) async
    func handleAuthorizationFailure(
        statusCode: Int,
        filters: [String: String],
        matching hint: PortalContext
    ) async
}

nonisolated struct RuntimeStudentGradesOfflineCache: StudentGradesOfflineCache {
    func isOfflineSession() async -> Bool {
        await OfflinePersistenceRuntime.isOfflineSession
    }

    func read(filters: [String: String], matching hint: PortalContext) async -> StudentGrades? {
        guard let exactFilters = await OfflinePersistenceRuntime.uniquelyAuthorizedFilters(
            module: .grades,
            requestedFilters: filters,
            matching: hint
        ),
        let snapshot = try? await OfflinePersistenceRuntime.read(
            module: .grades,
            filters: exactFilters,
            matching: hint
        ) else { return nil }
        let freshnessClock: any OfflineMonotonicClock
#if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--ui-test-stale-grades-clock") {
            freshnessClock = StaleGradesUITestMonotonicClock()
        } else {
            freshnessClock = SystemOfflineMonotonicClock()
        }
#else
        freshnessClock = SystemOfflineMonotonicClock()
#endif
        return try? OfflineGradesCodec.decode(
            snapshot.payload,
            downloadedAt: snapshot.downloadedAt,
            isFresh: snapshot.isFresh(using: freshnessClock),
            academicPeriodId: exactFilters["academicPeriodId"]
        )
    }

    func onlineResponseSucceeded(matching hint: PortalContext) async {
        await OfflinePersistenceRuntime.onlineResponseSucceeded(matching: hint)
    }

    func save(
        response: ApiStudentGradesResponseDto,
        filters: [String: String],
        grant: OfflineGrantReceipt,
        matching hint: PortalContext
    ) async {
        guard let payload = try? OfflineGradesCodec.encode(response, filters: filters) else { return }
        _ = await OfflinePersistenceRuntime.saveAuthorizedSnapshot(
            module: .grades,
            payload: payload,
            grant: grant,
            filters: filters,
            matching: hint
        )
    }

    func handleAuthorizationFailure(
        statusCode: Int,
        filters: [String: String],
        matching hint: PortalContext
    ) async {
        await OfflinePersistenceRuntime.handleAuthorizationFailure(
            statusCode: statusCode,
            module: .grades,
            filters: filters,
            matching: hint
        )
    }
}
