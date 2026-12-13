import Foundation

private enum OfflineFallbackSuppressedError: Error {
    case authentication(AuthenticationError)
    case request(HTTPClientError)
}

/// Composite adapter for student academic endpoints. Feature-specific DTOs and mappers live
/// under `Data/Student/<Feature>`; this adapter intentionally centralizes authenticated HTTP
/// refresh, grant/context validation, temporary-failure policy, and offline-cache coordination.
/// Splitting it into endpoint wrappers would duplicate those security-sensitive cross-cutting rules.
nonisolated struct StudentDashboardRemoteRepository: StudentDashboardRepository {
    private let httpClient: any HTTPClient
    private let authenticationRepository: any AuthenticationRepository
    private let offlineGrantSource: any OfflineGrantReceiptSource
    private let dashboardOfflineCache: any StudentDashboardOfflineCache
    private let gradesOfflineCache: any StudentGradesOfflineCache
    private let attendanceOfflineCache: any StudentAttendanceOfflineCache
    private let authenticationChallengeHandler: @Sendable () async -> Void

    init(
        httpClient: any HTTPClient,
        authenticationRepository: any AuthenticationRepository,
        offlineGrantSource: any OfflineGrantReceiptSource = NoOfflineGrantReceiptSource(),
        dashboardOfflineCache: any StudentDashboardOfflineCache = RuntimeStudentDashboardOfflineCache(),
        gradesOfflineCache: any StudentGradesOfflineCache = RuntimeStudentGradesOfflineCache(),
        attendanceOfflineCache: any StudentAttendanceOfflineCache = RuntimeStudentAttendanceOfflineCache(),
        authenticationChallengeHandler: @escaping @Sendable () async -> Void = {
            await OfflinePersistenceRuntime.authenticationChallengeReceived()
        }
    ) {
        self.httpClient = httpClient
        self.authenticationRepository = authenticationRepository
        self.offlineGrantSource = offlineGrantSource
        self.dashboardOfflineCache = dashboardOfflineCache
        self.gradesOfflineCache = gradesOfflineCache
        self.attendanceOfflineCache = attendanceOfflineCache
        self.authenticationChallengeHandler = authenticationChallengeHandler
    }

    func load(context: StudentDashboardContext) async throws -> StudentDashboard {
        guard !context.schoolId.isEmpty else {
            throw StudentDashboardFailure.institutionAccessDenied
        }
        let filters = dashboardOfflineFilters(context: context)
        // A read-only offline portal uses only the signed Dashboard scope; it must
        // not attempt an online token read or treat denial as a network fallback.
        if await dashboardOfflineCache.isOfflineSession() {
            guard let filters,
                  let hint = context.offlineSelectionHint,
                  let cached = await dashboardOfflineCache.read(filters: filters, matching: hint) else {
                throw StudentDashboardFailure.networkUnavailable
            }
            return cached
        }

        let token: String
        do {
            token = try await authenticationRepository.validAccessToken()
        } catch let error as AuthenticationError {
            if isTemporaryAuthenticationFailure(error),
               let filters,
               let hint = context.offlineSelectionHint,
               let cached = await dashboardOfflineCache.read(filters: filters, matching: hint) {
                return cached
            }
            throw map(error)
        }

#if DEBUG
        await StudentDashboardRefreshTestMarker.recordIfEnabled(stage: "repository")
#endif
        let queryItems = context.academicYearId.map {
            [URLQueryItem(name: "academicYearId", value: $0)]
        } ?? []
        do {
            let response = try await sendWithRefresh(
                APIRequest(
                    path: "student-portal/dashboard",
                    method: .get,
                    bearerToken: token,
                    headers: ["X-School-Id": context.schoolId],
                    queryItems: queryItems
                ),
                as: ApiStudentDashboardResponseDto.self
            )
            var dashboard = StudentDashboardMapper.map(response)
            if let hint = context.offlineSelectionHint, let filters {
                await dashboardOfflineCache.onlineResponseSucceeded(matching: hint)
                if let receipt = await offlineGrantSource.receipt(for: .dashboard, filters: filters, matching: hint),
                   let downloadedAt = await dashboardOfflineCache.save(
                    response: response,
                    filters: filters,
                    grant: receipt,
                    matching: hint
                   ) {
                    dashboard = dashboard.withOfflineStorageMetadata(downloadedAt: downloadedAt)
                }
            }
            return dashboard
        } catch let error as OfflineFallbackSuppressedError {
            throw map(error)
        } catch let error as HTTPClientError {
            if case .http(let status, _) = error, status == 401 || status == 403 {
                if let hint = context.offlineSelectionHint, let filters {
                    await dashboardOfflineCache.handleAuthorizationFailure(
                        statusCode: status,
                        filters: filters,
                        matching: hint
                    )
                }
                throw map(error)
            }
            if isTemporaryRequestFailure(error), let filters,
               let hint = context.offlineSelectionHint,
               let cached = await dashboardOfflineCache.read(filters: filters, matching: hint) {
                return cached
            }
            throw map(error)
        } catch let error as AuthenticationError {
            if isTemporaryAuthenticationFailure(error),
               let filters,
               let hint = context.offlineSelectionHint,
               let cached = await dashboardOfflineCache.read(filters: filters, matching: hint) {
                return cached
            }
            throw map(error)
        }
    }

    private func dashboardOfflineFilters(context: StudentDashboardContext) -> [String: String]? {
        guard let academicYearId = context.academicYearId else { return [:] }
        guard UUID(uuidString: academicYearId) != nil else { return nil }
        return ["academicYearId": academicYearId.lowercased()]
    }

    func loadSubjectDetail(context: StudentDashboardContext, assignmentId: String) async throws -> StudentSubjectDetail {
        guard !context.schoolId.isEmpty, !assignmentId.isEmpty else {
            throw StudentDashboardFailure.institutionAccessDenied
        }
        let token: String
        do {
            token = try await authenticationRepository.validAccessToken()
        } catch let error as AuthenticationError {
            throw map(error)
        }
        do {
            let response = try await sendWithRefresh(
                APIRequest(
                    path: "student-portal/subjects/\(assignmentId)",
                    method: .get,
                    bearerToken: token,
                    headers: ["X-School-Id": context.schoolId]
                ),
                as: ApiStudentSubjectDetailDto.self
            )
            return StudentSubjectsMapper.map(response)
        } catch let error as OfflineFallbackSuppressedError {
            throw map(error)
        } catch let error as HTTPClientError {
            throw map(error)
        } catch let error as AuthenticationError {
            throw map(error)
        }
    }

    func loadSubjects(context: StudentDashboardContext) async throws -> [StudentDashboardSubject] {
        guard !context.schoolId.isEmpty else { throw StudentDashboardFailure.institutionAccessDenied }
        if await OfflinePersistenceRuntime.isOfflineSession {
            guard let cached = await cachedSubjects(context) else { throw StudentDashboardFailure.networkUnavailable }
            return cached
        }
        let token: String
        do {
            token = try await authenticationRepository.validAccessToken()
        } catch let error as AuthenticationError {
            throw map(error)
        }
        let queryItems = context.academicYearId.map { [URLQueryItem(name: "academicYearId", value: $0)] } ?? []
        do {
            let response = try await sendWithRefresh(
                APIRequest(path: "student-portal/subjects", method: .get, bearerToken: token, headers: ["X-School-Id": context.schoolId], queryItems: queryItems),
                as: [ApiStudentSubjectResponseDto].self
            )
            let mapped = response.map(StudentSubjectsMapper.mapSubject)
            if let hint = context.offlineSelectionHint {
                await OfflinePersistenceRuntime.onlineResponseSucceeded(matching: hint)
                await persistSubjects(response, hint: hint)
            }
            return mapped
        } catch let error as OfflineFallbackSuppressedError {
            throw map(error)
        } catch let error as HTTPClientError {
            if case .http(let status, _) = error, status == 401 || status == 403 {
                if let hint = context.offlineSelectionHint {
                    await OfflinePersistenceRuntime.handleAuthorizationFailure(statusCode: status, module: .subjects, matching: hint)
                }
                throw map(error)
            }
            if isTemporaryRequestFailure(error), let cached = await cachedSubjects(context) { return cached }
            throw map(error)
        } catch let error as AuthenticationError {
            throw map(error)
        }
    }

    func loadSchedule(context: StudentDashboardContext) async throws -> [StudentDashboardScheduleEntry] {
        guard !context.schoolId.isEmpty else { throw StudentDashboardFailure.institutionAccessDenied }
        if await OfflinePersistenceRuntime.isOfflineSession {
            guard let cached = await cachedSchedule(context) else { throw StudentDashboardFailure.networkUnavailable }
            return cached
        }
        let token: String
        do {
            token = try await authenticationRepository.validAccessToken()
        } catch let error as AuthenticationError {
            throw map(error)
        }
        let queryItems = context.academicYearId.map { [URLQueryItem(name: "academicYearId", value: $0)] } ?? []
        do {
            let response = try await sendWithRefresh(
                APIRequest(path: "student-portal/schedule", method: .get, bearerToken: token, headers: ["X-School-Id": context.schoolId], queryItems: queryItems),
                as: [ApiStudentScheduleDto].self
            )
            let mapped = response.map(StudentScheduleMapper.mapSchedule)
            if let hint = context.offlineSelectionHint {
                await OfflinePersistenceRuntime.onlineResponseSucceeded(matching: hint)
                await persistSchedule(response, hint: hint)
            }
            return mapped
        } catch let error as OfflineFallbackSuppressedError {
            throw map(error)
        } catch let error as HTTPClientError {
            if case .http(let status, _) = error, status == 401 || status == 403 {
                if let hint = context.offlineSelectionHint {
                    await OfflinePersistenceRuntime.handleAuthorizationFailure(statusCode: status, module: .schedule, matching: hint)
                }
                throw map(error)
            }
            if isTemporaryRequestFailure(error), let cached = await cachedSchedule(context) { return cached }
            throw map(error)
        } catch let error as AuthenticationError {
            throw map(error)
        }
    }

    private func persistSubjects(_ response: [ApiStudentSubjectResponseDto], hint: PortalContext) async {
        guard let payload = try? OfflineSubjectsScheduleCodec.encodeSubjects(response),
              let receipt = await offlineGrantSource.receipt(for: .subjects, matching: hint) else { return }
        _ = await OfflinePersistenceRuntime.saveAuthorizedSnapshot(
            module: .subjects, payload: payload, grant: receipt, matching: hint
        )
    }

    private func persistSchedule(_ response: [ApiStudentScheduleDto], hint: PortalContext) async {
        guard let payload = try? OfflineSubjectsScheduleCodec.encodeSchedule(response),
              let receipt = await offlineGrantSource.receipt(for: .schedule, matching: hint) else { return }
        _ = await OfflinePersistenceRuntime.saveAuthorizedSnapshot(
            module: .schedule, payload: payload, grant: receipt, matching: hint
        )
    }

    private func cachedSubjects(_ context: StudentDashboardContext) async -> [StudentDashboardSubject]? {
        guard let hint = context.offlineSelectionHint,
              let snapshot = try? await OfflinePersistenceRuntime.read(module: .subjects, matching: hint) else { return nil }
        let subjects = try? OfflineSubjectsScheduleCodec.decodeSubjects(snapshot.payload)
#if DEBUG
        await UITestOfflinePersistenceDiagnostics.record(
            event: "snapshot_payload_decode",
            fields: ["payloadDecoded": subjects != nil]
        )
#endif
        return subjects
    }

    private func cachedSchedule(_ context: StudentDashboardContext) async -> [StudentDashboardScheduleEntry]? {
        guard let hint = context.offlineSelectionHint,
              let snapshot = try? await OfflinePersistenceRuntime.read(module: .schedule, matching: hint) else { return nil }
        return try? OfflineSubjectsScheduleCodec.decodeSchedule(snapshot.payload)
    }

    private func isTemporaryRequestFailure(_ error: HTTPClientError) -> Bool {
        switch error {
        case .networkUnavailable, .timedOut:
            true
        case .http(let status, _):
            status == 429 || (500...599).contains(status)
        case .invalidURL, .encoding, .invalidResponse, .decoding, .cancelled:
            false
        }
    }

    func loadGrades(context: StudentDashboardContext, academicPeriodId: String?) async throws -> StudentGrades {
        guard !context.schoolId.isEmpty else { throw StudentDashboardFailure.institutionAccessDenied }
        let filters = gradesOfflineFilters(context: context, academicPeriodId: academicPeriodId)
        if await gradesOfflineCache.isOfflineSession() {
            guard let filters,
                  let hint = context.offlineSelectionHint,
                  let cached = await gradesOfflineCache.read(filters: filters, matching: hint) else {
                throw StudentDashboardFailure.networkUnavailable
            }
            return cached
        }
        let token: String
        do {
            token = try await authenticationRepository.validAccessToken()
        } catch let error as AuthenticationError {
            if isTemporaryAuthenticationFailure(error),
               let filters,
               let hint = context.offlineSelectionHint,
               let cached = await gradesOfflineCache.read(filters: filters, matching: hint) {
                return cached
            }
            throw map(error)
        }
        var queryItems = context.academicYearId.map { [URLQueryItem(name: "academicYearId", value: $0)] } ?? []
        if let academicPeriodId, !academicPeriodId.isEmpty {
            queryItems.append(URLQueryItem(name: "academicPeriodId", value: academicPeriodId))
        }
        do {
            let response = try await sendWithRefresh(
                APIRequest(path: "student-portal/grades", method: .get, bearerToken: token, headers: ["X-School-Id": context.schoolId], queryItems: queryItems),
                as: ApiStudentGradesResponseDto.self
            )
            let mapped = StudentGradesMapper.map(response)
            if let hint = context.offlineSelectionHint, let filters {
                await gradesOfflineCache.onlineResponseSucceeded(matching: hint)
                await persistGrades(response, filters: filters, hint: hint)
            }
            return mapped
        } catch let error as OfflineFallbackSuppressedError {
            throw map(error)
        } catch let error as HTTPClientError {
            if case .http(let status, _) = error, status == 401 || status == 403 {
                if let hint = context.offlineSelectionHint, let filters {
                    await gradesOfflineCache.handleAuthorizationFailure(
                        statusCode: status,
                        filters: filters,
                        matching: hint
                    )
                }
                throw map(error)
            }
            if isTemporaryRequestFailure(error), let filters,
               let hint = context.offlineSelectionHint,
               let cached = await gradesOfflineCache.read(filters: filters, matching: hint) {
                return cached
            }
            throw map(error)
        } catch let error as AuthenticationError {
            if isTemporaryAuthenticationFailure(error),
               let filters,
               let hint = context.offlineSelectionHint,
               let cached = await gradesOfflineCache.read(filters: filters, matching: hint) {
                return cached
            }
            throw map(error)
        }
    }

    private func gradesOfflineFilters(
        context: StudentDashboardContext,
        academicPeriodId: String?
    ) -> [String: String]? {
        var filters: [String: String] = [:]
        if let academicYearId = context.academicYearId {
            guard UUID(uuidString: academicYearId) != nil else { return nil }
            filters["academicYearId"] = academicYearId.lowercased()
        }
        if let academicPeriodId, !academicPeriodId.isEmpty {
            guard UUID(uuidString: academicPeriodId) != nil else { return nil }
            filters["academicPeriodId"] = academicPeriodId.lowercased()
        }
        return filters
    }

    private func persistGrades(
        _ response: ApiStudentGradesResponseDto,
        filters: [String: String],
        hint: PortalContext
    ) async {
        let academicYearId = filters["academicYearId"]
            ?? response.academicYear?.id
            ?? response.enrollment?.academicYear.id
        guard let academicYearId, UUID(uuidString: academicYearId) != nil else { return }

        let academicPeriodId = filters["academicPeriodId"]
            ?? (response.periods.count == 1 ? response.periods.first?.id : nil)
        guard let academicPeriodId, UUID(uuidString: academicPeriodId) != nil else { return }

        let exactFilters = [
            "academicYearId": academicYearId.lowercased(),
            "academicPeriodId": academicPeriodId.lowercased()
        ]
        guard let receipt = await offlineGrantSource.receipt(
            for: .grades,
            filters: exactFilters,
            matching: hint
        ) else { return }
        await gradesOfflineCache.save(response: response, filters: exactFilters, grant: receipt, matching: hint)
    }

    private func isTemporaryAuthenticationFailure(_ error: AuthenticationError) -> Bool {
        error == .networkUnavailable || error == .timedOut
    }

    func loadAttendance(context: StudentDashboardContext, filters: StudentAttendanceFilters) async throws -> StudentAttendance {
        guard !context.schoolId.isEmpty else { throw StudentDashboardFailure.institutionAccessDenied }
        let offlineFilters = attendanceOfflineFilters(context: context, filters: filters)
        if await attendanceOfflineCache.isOfflineSession() {
            guard let offlineFilters,
                  let hint = context.offlineSelectionHint,
                  let cached = await attendanceOfflineCache.read(filters: offlineFilters, matching: hint) else {
                throw StudentDashboardFailure.networkUnavailable
            }
            return cached
        }
        let token: String
        do {
            token = try await authenticationRepository.validAccessToken()
        } catch let error as AuthenticationError {
            if isTemporaryAuthenticationFailure(error),
               let offlineFilters,
               let hint = context.offlineSelectionHint,
               let cached = await attendanceOfflineCache.read(filters: offlineFilters, matching: hint) {
                return cached
            }
            throw map(error)
        }
        var queryItems = context.academicYearId.map { [URLQueryItem(name: "academicYearId", value: $0)] } ?? []
        let optionalFilters: [(String, String?)] = [
            ("from", filters.from),
            ("to", filters.to),
            ("academicPeriodId", filters.academicPeriodId),
            ("subjectId", filters.subjectId),
            ("status", filters.status)
        ]
        for (name, value) in optionalFilters {
            if let value, !value.isEmpty { queryItems.append(URLQueryItem(name: name, value: value)) }
        }
        do {
            let response = try await sendWithRefresh(
                APIRequest(path: "student-portal/attendance", method: .get, bearerToken: token, headers: ["X-School-Id": context.schoolId], queryItems: queryItems),
                as: ApiStudentAttendanceResponseDto.self
            )
            let mapped = StudentAttendanceMapper.map(response)
            if let hint = context.offlineSelectionHint, let offlineFilters {
                await attendanceOfflineCache.onlineResponseSucceeded(matching: hint)
                await persistAttendance(response, filters: offlineFilters, hint: hint)
            }
            return mapped
        } catch let error as OfflineFallbackSuppressedError {
            throw map(error)
        } catch let error as HTTPClientError {
            if case .http(let status, _) = error, status == 401 || status == 403 {
                if let hint = context.offlineSelectionHint, let offlineFilters {
                    await attendanceOfflineCache.handleAuthorizationFailure(
                        statusCode: status,
                        filters: offlineFilters,
                        matching: hint
                    )
                }
                throw map(error)
            }
            if isTemporaryRequestFailure(error), let offlineFilters,
               let hint = context.offlineSelectionHint,
               let cached = await attendanceOfflineCache.read(filters: offlineFilters, matching: hint) {
                return cached
            }
            throw map(error)
        } catch let error as AuthenticationError {
            if isTemporaryAuthenticationFailure(error),
               let offlineFilters,
               let hint = context.offlineSelectionHint,
               let cached = await attendanceOfflineCache.read(filters: offlineFilters, matching: hint) {
                return cached
            }
            throw map(error)
        }
    }

    private func attendanceOfflineFilters(
        context: StudentDashboardContext,
        filters: StudentAttendanceFilters
    ) -> [String: String]? {
        // Offline grants currently authorize only academic year and period. A
        // snapshot is usable only when the request exactly matches that scope.
        guard filters.from == nil, filters.to == nil, filters.subjectId == nil, filters.status == nil else { return nil }
        var requestedFilters: [String: String] = [:]
        if let academicPeriodId = filters.academicPeriodId, !academicPeriodId.isEmpty {
            guard UUID(uuidString: academicPeriodId) != nil else { return nil }
            requestedFilters["academicPeriodId"] = academicPeriodId.lowercased()
        }
        if let academicYearId = context.academicYearId {
            guard UUID(uuidString: academicYearId) != nil else { return nil }
            requestedFilters["academicYearId"] = academicYearId.lowercased()
        }
        return requestedFilters
    }

    private func persistAttendance(
        _ response: ApiStudentAttendanceResponseDto,
        filters: [String: String],
        hint: PortalContext
    ) async {
        let requestedPeriodId = filters["academicPeriodId"]?.lowercased()
        let academicPeriodId = requestedPeriodId
            ?? (response.periods.count == 1 ? response.periods.first?.id.lowercased() : nil)
        guard let academicPeriodId, UUID(uuidString: academicPeriodId) != nil,
              let academicYearId = response.academicYear?.id ?? response.enrollment?.academicYear.id,
              UUID(uuidString: academicYearId) != nil else { return }
        let exactFilters = [
            "academicYearId": academicYearId.lowercased(),
            "academicPeriodId": academicPeriodId
        ]
        guard let receipt = await offlineGrantSource.receipt(
            for: .attendance,
            filters: exactFilters,
            matching: hint
        ) else { return }
        await attendanceOfflineCache.save(response: response, filters: exactFilters, grant: receipt, matching: hint)
    }

    private func map(_ error: AuthenticationError) -> StudentDashboardFailure {
        switch error {
        case .sessionExpired, .unauthorized, .noActiveSession:
            .unauthorized
        case .networkUnavailable, .timedOut:
            .networkUnavailable
        case .rateLimited:
            .rateLimited
        case .server:
            .server
        case .secureStorage:
            .secureStorage
        default:
            .unexpected
        }
    }

    private func sendWithRefresh<Response: Decodable & Sendable>(
        _ request: APIRequest,
        as type: Response.Type
    ) async throws -> Response {
        do {
            return try await httpClient.send(request, as: type)
        } catch let error as HTTPClientError {
            guard case .http(statusCode: 401, _) = error else { throw error }

            // Close the offline gate before refresh starts. A transient refresh failure
            // must not reach the ordinary HTTP/authentication cache-fallback branches.
            await authenticationChallengeHandler()
            guard let rejectedToken = request.bearerToken else { throw error }

            let refreshedToken: String
            do {
                refreshedToken = try await authenticationRepository
                    .refreshAccessToken(afterUnauthorizedAccessToken: rejectedToken)
            } catch let authenticationError as AuthenticationError {
                if authenticationError == .cancelled {
                    throw HTTPClientError.cancelled
                }
                if isTemporaryAuthenticationFailure(authenticationError) {
                    throw OfflineFallbackSuppressedError.authentication(authenticationError)
                }
                throw authenticationError
            }

            let retry = APIRequest(
                path: request.path,
                method: request.method,
                body: request.body,
                bearerToken: refreshedToken,
                headers: request.headers,
                queryItems: request.queryItems
            )
            do {
                return try await httpClient.send(retry, as: type)
            } catch let retryError as HTTPClientError {
                if case .http(statusCode: 401, _) = retryError {
                    try await authenticationRepository.invalidateSession(ifAccessToken: refreshedToken)
                }
                if isTemporaryRequestFailure(retryError) {
                    throw OfflineFallbackSuppressedError.request(retryError)
                }
                throw retryError
            }
        }
    }

    private func map(_ error: OfflineFallbackSuppressedError) -> StudentDashboardFailure {
        switch error {
        case .authentication(let authenticationError): map(authenticationError)
        case .request(let requestError): map(requestError)
        }
    }

    private func map(_ error: HTTPClientError) -> StudentDashboardFailure {
        switch error {
        case .networkUnavailable, .timedOut:
            .networkUnavailable
        case .http(let statusCode, _):
            switch statusCode {
            case 400: .invalidAcademicYear
            case 401: .unauthorized
            case 403: .institutionAccessDenied
            case 429: .rateLimited
            case 500...599: .server
            default: .unexpected
            }
        case .cancelled:
            .unexpected
        case .invalidURL, .encoding, .invalidResponse, .decoding:
            .unexpected
        }
    }
}
