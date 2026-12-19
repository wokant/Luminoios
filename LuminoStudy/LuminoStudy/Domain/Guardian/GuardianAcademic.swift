import Foundation

nonisolated struct GuardianAcademicSubject: Decodable, Equatable, Identifiable, Sendable {
    let assignmentID: String
    let subjectID: String
    var iconKey: String? = nil
    var colorKey: String? = nil
    let name: String
    let code: String?
    var id: String { assignmentID }

    enum CodingKeys: String, CodingKey {
        case assignmentID = "assignmentId"
        case subjectID = "subjectId"
        case iconKey, colorKey
        case name
        case code
    }
}

nonisolated struct GuardianAcademicSubjectSchedule: Decodable, Equatable, Identifiable, Sendable {
    let dayOfWeek: Int
    let startsAt: String
    let endsAt: String
    let room: String?
    var id: String { "\(dayOfWeek)|\(startsAt)|\(endsAt)|\(room ?? "")" }
}

nonisolated struct GuardianAcademicSubjectDetail: Decodable, Equatable, Sendable {
    let studentID: String
    let academicYearID: String
    let assignmentID: String
    let subjectID: String
    var iconKey: String? = nil
    var colorKey: String? = nil
    let name: String
    let code: String?
    let schedule: [GuardianAcademicSubjectSchedule]

    enum CodingKeys: String, CodingKey {
        case studentID = "studentId"
        case academicYearID = "academicYearId"
        case assignmentID = "assignmentId"
        case subjectID = "subjectId"
        case iconKey, colorKey
        case name
        case code
        case schedule
    }
}

nonisolated struct GuardianAcademicSubjectsResponse: Decodable, Equatable, Sendable {
    let studentID: String
    let academicYearID: String
    let items: [GuardianAcademicSubject]

    enum CodingKeys: String, CodingKey {
        case studentID = "studentId"
        case academicYearID = "academicYearId"
        case items
    }
}

nonisolated struct GuardianAcademicScheduleResponse: Decodable, Equatable, Sendable {
    let studentID: String
    let academicYearID: String
    let items: [GuardianAcademicScheduleItem]

    enum CodingKeys: String, CodingKey {
        case studentID = "studentId"
        case academicYearID = "academicYearId"
        case items
    }
}

nonisolated struct GuardianAcademicScheduleItem: Decodable, Equatable, Identifiable, Sendable {
    let id: String
    let assignmentID: String
    let dayOfWeek: Int
    let startsAt: String
    let endsAt: String
    let room: String?
    let subject: GuardianAcademicScheduleSubject

    enum CodingKeys: String, CodingKey {
        case id
        case assignmentID = "assignmentId"
        case dayOfWeek
        case startsAt
        case endsAt
        case room
        case subject
    }
}

nonisolated struct GuardianAcademicScheduleSubject: Decodable, Equatable, Sendable {
    var iconKey: String? = nil
    var colorKey: String? = nil
    let name: String
}

nonisolated protocol GuardianSubjectsRepository: Sendable {
    func loadSubjects(schoolID: String, studentID: String, academicYearID: String) async throws -> GuardianAcademicSubjectsResponse
}

nonisolated protocol GuardianSubjectDetailRepository: Sendable {
    func loadSubjectDetail(schoolID: String, studentID: String, assignmentID: String, academicYearID: String) async throws -> GuardianAcademicSubjectDetail
}

nonisolated protocol GuardianScheduleRepository: Sendable {
    func loadSchedule(schoolID: String, studentID: String, academicYearID: String) async throws -> GuardianAcademicScheduleResponse
}

nonisolated struct GuardianAcademicRemoteRepository: GuardianSubjectsRepository, GuardianSubjectDetailRepository, GuardianScheduleRepository {
    private let httpClient: any HTTPClient
    private let authenticationRepository: any AuthenticationRepository

    init(httpClient: any HTTPClient, authenticationRepository: any AuthenticationRepository) {
        self.httpClient = httpClient
        self.authenticationRepository = authenticationRepository
    }

    func loadSubjects(schoolID: String, studentID: String, academicYearID: String) async throws -> GuardianAcademicSubjectsResponse {
        guard !schoolID.isEmpty, !studentID.isEmpty, !academicYearID.isEmpty else { throw HTTPClientError.invalidResponse }
        return try await httpClient.send(
            APIRequest(
                path: "guardian-portal/mobile/children/\(studentID)/subjects",
                method: .get,
                bearerToken: try await authenticationRepository.validAccessToken(),
                headers: ["X-School-Id": schoolID],
                queryItems: [URLQueryItem(name: "academicYearId", value: academicYearID)]
            ),
            as: GuardianAcademicSubjectsResponse.self
        )
    }

    func loadSubjectDetail(schoolID: String, studentID: String, assignmentID: String, academicYearID: String) async throws -> GuardianAcademicSubjectDetail {
        guard !schoolID.isEmpty, !studentID.isEmpty, !assignmentID.isEmpty, !academicYearID.isEmpty else {
            throw HTTPClientError.invalidResponse
        }
        let detail = try await httpClient.send(
            APIRequest(
                path: "guardian-portal/mobile/children/\(studentID)/subjects/\(assignmentID)",
                method: .get,
                bearerToken: try await authenticationRepository.validAccessToken(),
                headers: ["X-School-Id": schoolID],
                queryItems: [URLQueryItem(name: "academicYearId", value: academicYearID)]
            ),
            as: GuardianAcademicSubjectDetail.self
        )
        guard detail.studentID == studentID, detail.academicYearID == academicYearID,
              detail.assignmentID == assignmentID, !detail.subjectID.isEmpty, !detail.name.isEmpty,
              detail.schedule.allSatisfy({ !$0.startsAt.isEmpty && !$0.endsAt.isEmpty }) else {
            throw HTTPClientError.invalidResponse
        }
        return detail
    }

    func loadSchedule(schoolID: String, studentID: String, academicYearID: String) async throws -> GuardianAcademicScheduleResponse {
        guard !schoolID.isEmpty, !studentID.isEmpty, !academicYearID.isEmpty else { throw HTTPClientError.invalidResponse }
        return try await httpClient.send(
            APIRequest(
                path: "guardian-portal/mobile/children/\(studentID)/schedule",
                method: .get,
                bearerToken: try await authenticationRepository.validAccessToken(),
                headers: ["X-School-Id": schoolID],
                queryItems: [URLQueryItem(name: "academicYearId", value: academicYearID)]
            ),
            as: GuardianAcademicScheduleResponse.self
        )
    }
    func sendNotificationRequest<T: Decodable & Sendable>(path: String, schoolID: String, method: HTTPMethod = .get,
        body: Data? = nil, query: [URLQueryItem] = [], as type: T.Type) async throws -> T {
        guard !schoolID.isEmpty else { throw HTTPClientError.invalidResponse }
        return try await httpClient.send(APIRequest(path: path, method: method, body: body,
            bearerToken: try await authenticationRepository.validAccessToken(), headers: ["X-School-Id": schoolID],
            queryItems: query), as: type)
    }

    func sendContent(feature: GuardianContentFeature, schoolID: String, studentID: String, academicYearID: String) async throws -> GuardianContentPayload {
        guard !schoolID.isEmpty, !studentID.isEmpty, !academicYearID.isEmpty else { throw HTTPClientError.invalidResponse }
        if feature == .tasks {
            let request = APIRequest(
                path: "guardian-portal/mobile/children/\(studentID)/task-details", method: .get,
                bearerToken: try await authenticationRepository.validAccessToken(),
                headers: ["X-School-Id": schoolID],
                queryItems: [URLQueryItem(name: "academicYearId", value: academicYearID)]
            )
            let items = try await httpClient.send(request, as: [GuardianTaskItem].self)
            guard items.allSatisfy({ !$0.id.isEmpty }), Set(items.map(\.id)).count == items.count else {
                throw HTTPClientError.invalidResponse
            }
            return .tasks(GuardianContentResponse(studentId: studentID, academicYearId: academicYearID, items: items))
        }
        let request = APIRequest(
            path: "guardian-portal/mobile/children/\(studentID)/\(feature.rawValue)",
            method: .get,
            bearerToken: try await authenticationRepository.validAccessToken(),
            headers: ["X-School-Id": schoolID],
            queryItems: [URLQueryItem(name: "academicYearId", value: academicYearID)]
        )
        switch feature {
        case .tasks: throw HTTPClientError.invalidResponse
        case .news: return .news(try await httpClient.send(request, as: GuardianContentResponse<GuardianNewsItem>.self))
        case .events: return .events(try await httpClient.send(request, as: GuardianContentResponse<GuardianEventItem>.self))
        }
    }

    func sendProgress(feature: GuardianProgressFeature, schoolID: String, studentID: String, academicYearID: String, periodID: String?) async throws -> GuardianProgressPayload {
        guard !schoolID.isEmpty, !studentID.isEmpty, !academicYearID.isEmpty else { throw HTTPClientError.invalidResponse }
        var query = [URLQueryItem(name: "academicYearId", value: academicYearID)]
        if let periodID, !periodID.isEmpty { query.append(URLQueryItem(name: "academicPeriodId", value: periodID)) }
        let request = APIRequest(
            path: "guardian-portal/mobile/children/\(studentID)/\(feature.rawValue)",
            method: .get,
            bearerToken: try await authenticationRepository.validAccessToken(),
            headers: ["X-School-Id": schoolID],
            queryItems: query
        )
        switch feature {
        case .grades: return .grades(try await httpClient.send(request, as: GuardianGradesResponse.self))
        case .attendance: return .attendance(try await httpClient.send(request, as: GuardianAttendanceResponse.self))
        case .progress: return .progress(try await httpClient.send(request, as: GuardianProgressResponse.self))
        }
    }

}
