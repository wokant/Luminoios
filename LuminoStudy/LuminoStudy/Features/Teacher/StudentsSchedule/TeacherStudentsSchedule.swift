import Foundation

nonisolated struct TeacherStudent: Decodable, Equatable, Identifiable, Sendable {
    nonisolated struct StudentName: Decodable, Equatable, Sendable {
        let firstName: String
        let lastName: String
    }
    let id: String
    let student: StudentName
}

nonisolated struct TeacherScheduleEntry: Decodable, Equatable, Identifiable, Sendable {
    nonisolated struct Assignment: Decodable, Equatable, Sendable {
        let id: String
    }
    let id: String
    let dayOfWeek: Int
    let startsAt: String
    let endsAt: String
    let room: String?
    let teachingAssignment: Assignment
}

nonisolated protocol TeacherStudentsScheduleRepository: Sendable {
    func students(schoolID: String, assignmentID: String) async throws -> [TeacherStudent]
    func schedule(schoolID: String, assignment: TeacherAssignment) async throws -> [TeacherScheduleEntry]
}

nonisolated struct TeacherStudentsScheduleRemoteRepository: TeacherStudentsScheduleRepository {
    let httpClient: any HTTPClient
    let authenticationRepository: any AuthenticationRepository

    func students(schoolID: String, assignmentID: String) async throws -> [TeacherStudent] {
        guard !schoolID.isEmpty, !assignmentID.isEmpty,
              UUID(uuidString: assignmentID) != nil else { throw HTTPClientError.invalidResponse }
        let token = try await authenticationRepository.validAccessToken()
        let result = try await httpClient.send(
            APIRequest(path: "teacher-portal/mobile/assignments/\(assignmentID)/students", method: .get,
                       bearerToken: token, headers: ["X-School-Id": schoolID]),
            as: [TeacherStudent].self
        )
        guard result.allSatisfy({ !$0.id.isEmpty && !$0.student.firstName.isEmpty && !$0.student.lastName.isEmpty }),
              Set(result.map(\.id)).count == result.count else { throw HTTPClientError.decoding }
        return result
    }

    func schedule(schoolID: String, assignment: TeacherAssignment) async throws -> [TeacherScheduleEntry] {
        guard !schoolID.isEmpty, !assignment.id.isEmpty, !assignment.academicYear.id.isEmpty else {
            throw HTTPClientError.invalidResponse
        }
        let token = try await authenticationRepository.validAccessToken()
        let result = try await httpClient.send(
            APIRequest(path: "teacher-portal/schedule", method: .get, bearerToken: token,
                       headers: ["X-School-Id": schoolID],
                       queryItems: [URLQueryItem(name: "academicYearId", value: assignment.academicYear.id)]),
            as: [TeacherScheduleEntry].self
        )
        return result.filter { $0.teachingAssignment.id == assignment.id }
    }
}
