import Foundation

// Do not let a redirect replay an academic write to another endpoint.
final class TeacherWriteRedirectGuard: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    static let shared = TeacherWriteRedirectGuard()
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(["POST", "PATCH"].contains(task.originalRequest?.httpMethod ?? "") ? nil : request)
    }
}

nonisolated struct TeacherGradebook: Decodable, Equatable, Sendable {
    struct Assignment: Decodable, Equatable, Sendable { let id: String }
    struct Period: Decodable, Equatable, Identifiable, Sendable {
        let id: String
        let name: String
        let isClosed: Bool
    }
    struct Assessment: Decodable, Equatable, Identifiable, Sendable {
        struct Scale: Decodable, Equatable, Sendable { let minimum: String; let maximum: String }
        let id: String
        let name: String
        let academicPeriodId: String
        let maxScore: String
        let gradingScale: Scale
    }
    struct Student: Decodable, Equatable, Identifiable, Sendable {
        struct Name: Decodable, Equatable, Sendable { let firstName: String; let lastName: String }
        struct Grade: Decodable, Equatable, Sendable {
            let assessmentId: String
            let score: String
            let comment: String?
            let updatedAt: String
        }
        let enrollmentId: String
        let student: Name
        let grades: [Grade]
        var id: String { enrollmentId }
    }
    let assignment: Assignment
    let periods: [Period]
    let assessments: [Assessment]
    let students: [Student]
}

nonisolated struct TeacherGradeWrite: Encodable, Sendable {
    let assessmentId: String
    let enrollmentId: String
    let score: String
    let comment: String?
    let reason: String?
    let expectedUpdatedAt: String?

    enum CodingKeys: String, CodingKey { case assessmentId, enrollmentId, score, comment, reason, expectedUpdatedAt }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(assessmentId, forKey: .assessmentId)
        try container.encode(enrollmentId, forKey: .enrollmentId)
        try container.encode(score, forKey: .score)
        try container.encodeIfPresent(comment, forKey: .comment)
        try container.encodeIfPresent(reason, forKey: .reason)
        try container.encode(expectedUpdatedAt, forKey: .expectedUpdatedAt)
    }
}

nonisolated struct TeacherGradeReceipt: Decodable, Sendable {
    let assessmentId: String
    let enrollmentId: String
    let score: String
    let updatedAt: String
}

nonisolated protocol TeacherGradesRepository: Sendable {
    func load(schoolID: String, assignmentID: String) async throws -> TeacherGradebook
    func save(schoolID: String, write: TeacherGradeWrite) async throws -> TeacherGradeReceipt
}

nonisolated struct TeacherGradesRemoteRepository: TeacherGradesRepository {
    let httpClient: any HTTPClient
    let authenticationRepository: any AuthenticationRepository

    func load(schoolID: String, assignmentID: String) async throws -> TeacherGradebook {
        guard !schoolID.isEmpty, UUID(uuidString: assignmentID) != nil else { throw HTTPClientError.invalidResponse }
        let token = try await authenticationRepository.validAccessToken()
        let book = try await httpClient.send(
            APIRequest(path: "teacher-portal/mobile/gradebook", method: .get, bearerToken: token,
                       headers: ["X-School-Id": schoolID],
                       queryItems: [URLQueryItem(name: "teachingAssignmentId", value: assignmentID)]),
            as: TeacherGradebook.self
        )
        guard book.assignment.id == assignmentID else { throw HTTPClientError.invalidResponse }
        return book
    }

    func save(schoolID: String, write: TeacherGradeWrite) async throws -> TeacherGradeReceipt {
        guard !schoolID.isEmpty else { throw HTTPClientError.invalidResponse }
        let token = try await authenticationRepository.validAccessToken()
        return try await httpClient.send(
            APIRequest(path: "teacher-portal/mobile/grades", method: .post, body: try JSONEncoder().encode(write),
                       bearerToken: token, headers: ["X-School-Id": schoolID]),
            as: TeacherGradeReceipt.self
        )
    }
}
