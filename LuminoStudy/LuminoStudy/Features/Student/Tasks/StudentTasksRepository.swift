import Foundation

nonisolated struct StudentTaskYear: Decodable, Equatable, Identifiable, Sendable {
    let id: String
    let name: String
    let isCurrent: Bool
}

nonisolated struct StudentTaskSummary: Decodable, Equatable, Identifiable, Sendable {
    let id: String
    let title: String
    let dueAt: String?
    let subjectName: String
    let status: String
}

nonisolated protocol StudentTasksRepository: Sendable {
    func years(schoolID: String) async throws -> [StudentTaskYear]
    func list(schoolID: String, yearID: String) async throws -> [StudentTaskSummary]
}

nonisolated struct StudentTasksRemoteRepository: StudentTasksRepository {
    let httpClient: any HTTPClient
    let authenticationRepository: any AuthenticationRepository

    func years(schoolID: String) async throws -> [StudentTaskYear] {
        guard !schoolID.isEmpty else { throw HTTPClientError.invalidResponse }
        let token = try await authenticationRepository.validAccessToken()
        return try await httpClient.send(APIRequest(path: "student-portal/mobile/task-years", method: .get,
            bearerToken: token, headers: ["X-School-Id": schoolID]), as: [StudentTaskYear].self)
    }

    func list(schoolID: String, yearID: String) async throws -> [StudentTaskSummary] {
        guard !schoolID.isEmpty, UUID(uuidString: yearID) != nil else { throw HTTPClientError.invalidResponse }
        let token = try await authenticationRepository.validAccessToken()
        return try await httpClient.send(APIRequest(path: "student-portal/mobile/tasks", method: .get,
            bearerToken: token, headers: ["X-School-Id": schoolID],
            queryItems: [URLQueryItem(name: "academicYearId", value: yearID)]), as: [StudentTaskSummary].self)
    }
}

nonisolated struct UnconfiguredStudentTasksRepository: StudentTasksRepository {
    func years(schoolID: String) async throws -> [StudentTaskYear] { throw HTTPClientError.invalidResponse }
    func list(schoolID: String, yearID: String) async throws -> [StudentTaskSummary] { throw HTTPClientError.invalidResponse }
}
