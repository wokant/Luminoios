import Foundation

nonisolated struct StudentDashboardRemoteRepository: StudentDashboardRepository {
    private let httpClient: any HTTPClient
    private let authenticationRepository: any AuthenticationRepository

    init(
        httpClient: any HTTPClient,
        authenticationRepository: any AuthenticationRepository
    ) {
        self.httpClient = httpClient
        self.authenticationRepository = authenticationRepository
    }

    func load(context: StudentDashboardContext) async throws -> StudentDashboard {
        guard !context.schoolId.isEmpty else {
            throw StudentDashboardFailure.institutionAccessDenied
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
            return response.map(StudentDashboardMapper.mapSubject)
        } catch let error as HTTPClientError {
            throw map(error)
        } catch let error as AuthenticationError {
            throw map(error)
        }
    }

    func loadSchedule(context: StudentDashboardContext) async throws -> [StudentDashboardScheduleEntry] {
        guard !context.schoolId.isEmpty else { throw StudentDashboardFailure.institutionAccessDenied }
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
            return response.map(StudentDashboardMapper.mapSchedule)
        } catch let error as HTTPClientError {
            throw map(error)
        } catch let error as AuthenticationError {
            throw map(error)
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
