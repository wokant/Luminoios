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

nonisolated struct TeacherTaskOptions: Decodable, Sendable {
    struct Period: Decodable, Identifiable, Sendable { let id: String; let name: String; let isClosed: Bool }
    struct Scale: Decodable, Identifiable, Sendable { let id: String; let name: String; let minimum: String; let maximum: String }
    let periods: [Period]
    let scales: [Scale]
}

nonisolated struct TeacherTaskCreate: Encodable, Equatable, Sendable {
    let requestId: String
    let teachingAssignmentId: String
    let academicPeriodId: String
    let gradingScaleId: String
    let title: String
    let description: String?
    let dueAt: String?
    let maxScore: String
}

nonisolated struct TeacherTaskUpdate: Encodable, Sendable {
    let expectedUpdatedAt: String
    var title: String? = nil
    var description: String? = nil
    var dueAt: String? = nil
    var maxScore: String? = nil
    var status: String? = nil
}

nonisolated struct TeacherTaskSubmission: Decodable, Equatable, Identifiable, Sendable {
    struct Grade: Decodable, Equatable, Sendable {
        let score: String
        let feedback: String?
        let updatedAt: String
    }
    let id: String
    let enrollmentId: String
    let studentName: String
    let content: String?
    let submittedAt: String
    let status: String
    let grade: Grade?
}

nonisolated struct TeacherTaskGradeWrite: Encodable, Sendable {
    let enrollmentId: String
    let submissionId: String
    let expectedGradeUpdatedAt: String?
    let score: String
    let feedback: String?

    enum CodingKeys: String, CodingKey { case enrollmentId, submissionId, expectedGradeUpdatedAt, score, feedback }
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(enrollmentId, forKey: .enrollmentId)
        try container.encode(submissionId, forKey: .submissionId)
        try container.encode(expectedGradeUpdatedAt, forKey: .expectedGradeUpdatedAt)
        try container.encode(score, forKey: .score)
        try container.encode(feedback, forKey: .feedback)
    }
}

nonisolated struct TeacherTaskGradeReceipt: Decodable, Sendable {
    let id: String
    let score: String
    let feedback: String?
    let updatedAt: String
}

nonisolated protocol TeacherTasksRepository: Sendable {
    func grade(schoolID: String, taskID: String, input: TeacherTaskGradeWrite) async throws -> TeacherTaskGradeReceipt
    func submissions(schoolID: String, assignmentID: String, taskID: String) async throws -> [TeacherTaskSubmission]
    func options(schoolID: String, assignmentID: String) async throws -> TeacherTaskOptions
    func create(schoolID: String, input: TeacherTaskCreate) async throws -> TeacherTask
    func update(schoolID: String, taskID: String, input: TeacherTaskUpdate) async throws -> TeacherTask
    func list(schoolID: String, assignmentID: String) async throws -> [TeacherTask]
    func detail(schoolID: String, assignmentID: String, taskID: String) async throws -> TeacherTask
}

extension TeacherTasksRepository {
    func grade(schoolID: String, taskID: String, input: TeacherTaskGradeWrite) async throws -> TeacherTaskGradeReceipt { throw HTTPClientError.invalidResponse }

    func submissions(schoolID: String, assignmentID: String, taskID: String) async throws -> [TeacherTaskSubmission] { throw HTTPClientError.invalidResponse }

    func options(schoolID: String, assignmentID: String) async throws -> TeacherTaskOptions { throw HTTPClientError.invalidResponse }
    func create(schoolID: String, input: TeacherTaskCreate) async throws -> TeacherTask { throw HTTPClientError.invalidResponse }
    func update(schoolID: String, taskID: String, input: TeacherTaskUpdate) async throws -> TeacherTask { throw HTTPClientError.invalidResponse }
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

    func grade(schoolID: String, taskID: String, input: TeacherTaskGradeWrite) async throws -> TeacherTaskGradeReceipt {
        guard !schoolID.isEmpty, UUID(uuidString: taskID) != nil, UUID(uuidString: input.enrollmentId) != nil,
              UUID(uuidString: input.submissionId) != nil else { throw HTTPClientError.invalidResponse }
        let token = try await authenticationRepository.validAccessToken()
        return try await httpClient.send(APIRequest(path: "teacher-portal/mobile/tasks/" + taskID + "/grades", method: .post,
            body: try JSONEncoder().encode(input), bearerToken: token, headers: ["X-School-Id": schoolID]), as: TeacherTaskGradeReceipt.self)
    }

    func submissions(schoolID: String, assignmentID: String, taskID: String) async throws -> [TeacherTaskSubmission] {
        // Verify the task belongs to the selected assignment before requesting student content.
        _ = try await detail(schoolID: schoolID, assignmentID: assignmentID, taskID: taskID)
        let token = try await authenticationRepository.validAccessToken()
        return try await httpClient.send(APIRequest(path: "teacher-portal/mobile/tasks/" + taskID + "/submissions",
            method: .get, bearerToken: token, headers: ["X-School-Id": schoolID]), as: [TeacherTaskSubmission].self)
    }

    func options(schoolID: String, assignmentID: String) async throws -> TeacherTaskOptions {
        guard !schoolID.isEmpty, UUID(uuidString: assignmentID) != nil else { throw HTTPClientError.invalidResponse }
        let token = try await authenticationRepository.validAccessToken()
        return try await httpClient.send(APIRequest(path: "teacher-portal/mobile/tasks/context", method: .get,
            bearerToken: token, headers: ["X-School-Id": schoolID],
            queryItems: [URLQueryItem(name: "teachingAssignmentId", value: assignmentID)]), as: TeacherTaskOptions.self)
    }

    func create(schoolID: String, input: TeacherTaskCreate) async throws -> TeacherTask {
        guard !schoolID.isEmpty, UUID(uuidString: input.requestId) != nil,
              UUID(uuidString: input.teachingAssignmentId) != nil else { throw HTTPClientError.invalidResponse }
        let token = try await authenticationRepository.validAccessToken()
        let row = try await httpClient.send(APIRequest(path: "teacher-portal/mobile/tasks", method: .post,
            body: try JSONEncoder().encode(input), bearerToken: token, headers: ["X-School-Id": schoolID]), as: TeacherTask.self)
        guard row.id == input.requestId, row.teachingAssignment.id == input.teachingAssignmentId else { throw HTTPClientError.invalidResponse }
        return row
    }

    func update(schoolID: String, taskID: String, input: TeacherTaskUpdate) async throws -> TeacherTask {
        guard !schoolID.isEmpty, UUID(uuidString: taskID) != nil else { throw HTTPClientError.invalidResponse }
        let token = try await authenticationRepository.validAccessToken()
        let row = try await httpClient.send(APIRequest(path: "teacher-portal/mobile/tasks/" + taskID, method: .patch,
            body: try JSONEncoder().encode(input), bearerToken: token, headers: ["X-School-Id": schoolID]), as: TeacherTask.self)
        guard row.id == taskID else { throw HTTPClientError.invalidResponse }
        return row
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
