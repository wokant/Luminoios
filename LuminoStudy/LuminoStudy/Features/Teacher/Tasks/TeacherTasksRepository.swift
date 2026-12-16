import Foundation

nonisolated struct TeacherTask: Decodable, Equatable, Identifiable, Sendable {
    struct Named: Decodable, Equatable, Sendable { let name: String }
    struct Period: Decodable, Equatable, Sendable { let id: String; let name: String; let isClosed: Bool }
    struct Scale: Decodable, Equatable, Sendable { let id: String; let name: String; let minimum: String; let maximum: String }
    struct Assignment: Decodable, Equatable, Sendable { let id: String; let subject: Named; let classroom: Named }
    struct Count: Decodable, Equatable, Sendable { let submissions: Int }
    let id: String
    let title: String
    let description: String?
    let dueAt: String?
    let maxScore: String
    let status: String
    let updatedAt: String
    let academicPeriod: Period
    let gradingScale: Scale
    let teachingAssignment: Assignment
    let _count: Count
}

nonisolated protocol TeacherTasksRepository: Sendable {
    func list(schoolID: String, assignmentID: String) async throws -> [TeacherTask]
    func detail(schoolID: String, assignmentID: String, taskID: String) async throws -> TeacherTask
}

nonisolated struct TeacherTasksRemoteRepository: TeacherTasksRepository {
    let httpClient: any HTTPClient
    let authenticationRepository: any AuthenticationRepository

    private func request(schoolID: String, assignmentID: String, taskID: String? = nil) async throws -> APIRequest {
        guard !schoolID.isEmpty, UUID(uuidString: assignmentID) != nil,
              taskID == nil || UUID(uuidString: taskID!) != nil else { throw HTTPClientError.invalidResponse }
        let token = try await authenticationRepository.validAccessToken()
        let path = "teacher-portal/mobile/tasks" + (taskID.map { "/" + $0 } ?? "")
        return APIRequest(path: path, method: .get, bearerToken: token, headers: ["X-School-Id": schoolID],
                          queryItems: taskID == nil ? [URLQueryItem(name: "teachingAssignmentId", value: assignmentID)] : [])
    }

    func list(schoolID: String, assignmentID: String) async throws -> [TeacherTask] {
        let rows = try await httpClient.send(request(schoolID: schoolID, assignmentID: assignmentID), as: [TeacherTask].self)
        guard rows.allSatisfy({ $0.teachingAssignment.id == assignmentID }) else { throw HTTPClientError.invalidResponse }
        return rows
    }

    func detail(schoolID: String, assignmentID: String, taskID: String) async throws -> TeacherTask {
        let row = try await httpClient.send(request(schoolID: schoolID, assignmentID: assignmentID, taskID: taskID), as: TeacherTask.self)
        guard row.id == taskID, row.teachingAssignment.id == assignmentID else { throw HTTPClientError.invalidResponse }
        return row
    }
}
