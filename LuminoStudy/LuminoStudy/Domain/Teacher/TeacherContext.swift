import Foundation

nonisolated struct TeacherAssignment: Decodable, Equatable, Identifiable, Sendable {
    nonisolated struct Reference: Decodable, Equatable, Sendable {
        let id: String
        let name: String
        var iconKey: String? = nil
        var colorKey: String? = nil
    }

    let id: String
    let academicYear: Reference
    let classroom: Reference
    let subject: Reference

    var isValid: Bool {
        !id.isEmpty && !academicYear.id.isEmpty && !academicYear.name.isEmpty &&
            !classroom.id.isEmpty && !classroom.name.isEmpty && !subject.id.isEmpty && !subject.name.isEmpty
    }
}

nonisolated protocol TeacherContextRepository: Sendable {
    func load(schoolID: String) async throws -> [TeacherAssignment]
}

nonisolated struct TeacherContextRemoteRepository: TeacherContextRepository {
    let httpClient: any HTTPClient
    let authenticationRepository: any AuthenticationRepository

    func load(schoolID: String) async throws -> [TeacherAssignment] {
        guard !schoolID.isEmpty else { throw HTTPClientError.invalidResponse }
        let token = try await authenticationRepository.validAccessToken()
        let assignments = try await httpClient.send(
            APIRequest(path: "teacher-portal/assignments", method: .get, bearerToken: token,
                       headers: ["X-School-Id": schoolID]),
            as: [TeacherAssignment].self
        )
        guard assignments.allSatisfy(\.isValid),
              Set(assignments.map(\.id)).count == assignments.count else {
            throw HTTPClientError.decoding
        }
        return assignments
    }
}
