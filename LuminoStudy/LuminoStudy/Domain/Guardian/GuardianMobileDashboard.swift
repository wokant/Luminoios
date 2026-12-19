import Foundation

nonisolated struct GuardianDashboardStudent: Decodable, Equatable, Sendable {
    let studentID: String
    let firstName: String
    let lastName: String

    var displayName: String { "\(firstName) \(lastName)" }

    enum CodingKeys: String, CodingKey {
        case studentID = "studentId"
        case firstName
        case lastName
    }
}

nonisolated struct GuardianDashboardAcademicYear: Decodable, Equatable, Sendable {
    let id: String
    let name: String
    let isCurrent: Bool
}

nonisolated struct GuardianDashboardEnrollment: Decodable, Equatable, Sendable {
    let academicYear: GuardianDashboardAcademicYear
    let classroom: GuardianDashboardClassroom
}

nonisolated struct GuardianDashboardClassroom: Decodable, Equatable, Sendable {
    let name: String
    let gradeLevel: String?
}

nonisolated struct GuardianDashboardPeriodSummary: Decodable, Equatable, Identifiable, Sendable {
    let periodID: String
    let period: String
    let weightedAverage: String

    var id: String { periodID }

    enum CodingKeys: String, CodingKey {
        case periodID = "periodId"
        case period
        case weightedAverage
    }
}

nonisolated struct GuardianMobileDashboard: Decodable, Equatable, Sendable {
    let student: GuardianDashboardStudent
    let enrollment: GuardianDashboardEnrollment?
    let summary: [GuardianDashboardPeriodSummary]
    var subjects: [GuardianAcademicSubject]? = nil
    var news: [GuardianNewsItem]? = nil
}

nonisolated protocol GuardianDashboardRepository: Sendable {
    func load(schoolID: String, studentID: String) async throws -> GuardianMobileDashboard
}

nonisolated struct GuardianDashboardRemoteRepository: GuardianDashboardRepository {
    private let httpClient: any HTTPClient
    private let authenticationRepository: any AuthenticationRepository

    init(httpClient: any HTTPClient, authenticationRepository: any AuthenticationRepository) {
        self.httpClient = httpClient
        self.authenticationRepository = authenticationRepository
    }

    func load(schoolID: String, studentID: String) async throws -> GuardianMobileDashboard {
        guard !schoolID.isEmpty, !studentID.isEmpty else { throw HTTPClientError.invalidResponse }
        let token = try await authenticationRepository.validAccessToken()
        let dashboard = try await httpClient.send(
            APIRequest(
                path: "guardian-portal/mobile/dashboard",
                method: .get,
                bearerToken: token,
                headers: ["X-School-Id": schoolID],
                queryItems: [URLQueryItem(name: "studentId", value: studentID)]
            ),
            as: GuardianMobileDashboard.self
        )
        guard dashboard.student.studentID == studentID,
              !dashboard.student.firstName.isEmpty,
              !dashboard.student.lastName.isEmpty,
              dashboard.summary.allSatisfy({ !$0.periodID.isEmpty && !$0.period.isEmpty }) else {
            throw HTTPClientError.decoding
        }
        return dashboard
    }
}
