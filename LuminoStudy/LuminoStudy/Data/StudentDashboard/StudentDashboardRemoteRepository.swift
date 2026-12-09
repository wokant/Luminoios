import Foundation

nonisolated struct StudentDashboardRemoteRepository: StudentDashboardRepository {
    private let httpClient: any HTTPClient
    private let authenticationRepository: any AuthenticationRepository
    private let offlineGrantSource: any OfflineGrantReceiptSource

    init(
        httpClient: any HTTPClient,
        authenticationRepository: any AuthenticationRepository,
        offlineGrantSource: any OfflineGrantReceiptSource = NoOfflineGrantReceiptSource()
    ) {
        self.httpClient = httpClient
        self.authenticationRepository = authenticationRepository
        self.offlineGrantSource = offlineGrantSource
    }

    func load(context: StudentDashboardContext) async throws -> StudentDashboard {
        guard !context.schoolId.isEmpty else {
            throw StudentDashboardFailure.institutionAccessDenied
        }
        // Dashboard persistence is delivered separately. Do not turn a read-only
        // authorized offline portal into a logout by attempting an online token read.
        if await OfflinePersistenceRuntime.isOfflineSession {
            throw StudentDashboardFailure.networkUnavailable
        }

        let token: String
        do {
            token = try await authenticationRepository.validAccessToken()
        } catch let error as AuthenticationError {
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
            return StudentDashboardMapper.map(response)
        } catch let error as HTTPClientError {
            throw map(error)
        } catch let error as AuthenticationError {
            throw map(error)
        }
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
            return StudentDashboardMapper.map(response)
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
            let mapped = response.map(StudentDashboardMapper.mapSubject)
            if let hint = context.offlineSelectionHint {
                await OfflinePersistenceRuntime.onlineResponseSucceeded(matching: hint)
                await persistSubjects(response, hint: hint)
            }
            return mapped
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
            let mapped = response.map(StudentDashboardMapper.mapSchedule)
            if let hint = context.offlineSelectionHint {
                await OfflinePersistenceRuntime.onlineResponseSucceeded(matching: hint)
                await persistSchedule(response, hint: hint)
            }
            return mapped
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
        return try? OfflineSubjectsScheduleCodec.decodeSubjects(snapshot.payload)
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
        let token: String
        do {
            token = try await authenticationRepository.validAccessToken()
        } catch let error as AuthenticationError {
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
            return StudentDashboardMapper.map(response)
        } catch let error as HTTPClientError {
            throw map(error)
        } catch let error as AuthenticationError {
            throw map(error)
        }
    }

    func loadAttendance(context: StudentDashboardContext, filters: StudentAttendanceFilters) async throws -> StudentAttendance {
        guard !context.schoolId.isEmpty else { throw StudentDashboardFailure.institutionAccessDenied }
        let token: String
        do {
            token = try await authenticationRepository.validAccessToken()
        } catch let error as AuthenticationError {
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
            return StudentDashboardMapper.map(response)
        } catch let error as HTTPClientError {
            throw map(error)
        } catch let error as AuthenticationError {
            throw map(error)
        }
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
            guard case .http(statusCode: 401, _) = error,
                  let rejectedToken = request.bearerToken else {
                throw error
            }

            let refreshedToken: String
            do {
                refreshedToken = try await authenticationRepository
                    .refreshAccessToken(afterUnauthorizedAccessToken: rejectedToken)
            } catch let authenticationError as AuthenticationError {
                if authenticationError == .cancelled {
                    throw HTTPClientError.cancelled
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
                throw retryError
            }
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
