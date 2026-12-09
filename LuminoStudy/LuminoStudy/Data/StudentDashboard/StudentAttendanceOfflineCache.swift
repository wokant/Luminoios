import Foundation

nonisolated protocol StudentAttendanceOfflineCache: Sendable {
    func isOfflineSession() async -> Bool
    func read(filters: [String: String], matching hint: PortalContext) async -> StudentAttendance?
    func onlineResponseSucceeded(matching hint: PortalContext) async
    func save(response: ApiStudentAttendanceResponseDto, filters: [String: String], grant: OfflineGrantReceipt, matching hint: PortalContext) async
    func handleAuthorizationFailure(statusCode: Int, filters: [String: String], matching hint: PortalContext) async
}

nonisolated struct RuntimeStudentAttendanceOfflineCache: StudentAttendanceOfflineCache {
    func isOfflineSession() async -> Bool {
        await OfflinePersistenceRuntime.isOfflineSession
    }

    func read(filters: [String: String], matching hint: PortalContext) async -> StudentAttendance? {
        guard let exactFilters = await OfflinePersistenceRuntime.uniquelyAuthorizedFilters(
            module: .attendance,
            requestedFilters: filters,
            matching: hint
        ),
        let periodID = exactFilters["academicPeriodId"],
        let snapshot = try? await OfflinePersistenceRuntime.read(
            module: .attendance,
            filters: exactFilters,
            matching: hint
        ) else { return nil }
        return try? OfflineAttendanceCodec.decode(
            snapshot.payload,
            downloadedAt: snapshot.downloadedAt,
            isFresh: snapshot.isFresh(using: SystemOfflineMonotonicClock()),
            academicPeriodId: periodID
        )
    }

    func onlineResponseSucceeded(matching hint: PortalContext) async {
        await OfflinePersistenceRuntime.onlineResponseSucceeded(matching: hint)
    }

    func save(response: ApiStudentAttendanceResponseDto, filters: [String: String], grant: OfflineGrantReceipt, matching hint: PortalContext) async {
        guard let payload = try? OfflineAttendanceCodec.encode(response, filters: filters) else { return }
        _ = await OfflinePersistenceRuntime.saveAuthorizedSnapshot(
            module: .attendance,
            payload: payload,
            grant: grant,
            filters: filters,
            matching: hint
        )
    }

    func handleAuthorizationFailure(statusCode: Int, filters: [String: String], matching hint: PortalContext) async {
        await OfflinePersistenceRuntime.handleAuthorizationFailure(
            statusCode: statusCode,
            module: .attendance,
            filters: filters,
            matching: hint
        )
    }
}
