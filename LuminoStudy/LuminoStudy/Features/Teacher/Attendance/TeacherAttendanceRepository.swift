import Foundation

nonisolated enum TeacherAttendanceStatus: String, Codable, CaseIterable, Sendable {
    case present = "PRESENT", absent = "ABSENT", late = "LATE", justified = "JUSTIFIED"
}

nonisolated struct TeacherAttendanceBook: Decodable, Equatable, Sendable {
    struct Assignment: Decodable, Equatable, Sendable { let id: String }
    struct Student: Decodable, Equatable, Identifiable, Sendable {
        struct Name: Decodable, Equatable, Sendable { let firstName: String; let lastName: String }
        struct Record: Decodable, Equatable, Sendable {
            let status: TeacherAttendanceStatus
            let note: String?
            let updatedAt: String
        }
        let enrollmentId: String
        let student: Name
        let record: Record?
        var id: String { enrollmentId }
    }
    let assignment: Assignment
    let date: String
    let writable: Bool
    let students: [Student]
}

nonisolated struct TeacherAttendanceWrite: Encodable, Sendable {
    let teachingAssignmentId: String
    let date: String
    let records: [Record]
    struct Record: Encodable, Sendable {
        let enrollmentId: String
        let status: TeacherAttendanceStatus
        let note: String?
        let expectedUpdatedAt: String?
        enum CodingKeys: String, CodingKey { case enrollmentId, status, note, expectedUpdatedAt }
        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(enrollmentId, forKey: .enrollmentId)
            try container.encode(status, forKey: .status)
            try container.encodeIfPresent(note, forKey: .note)
            try container.encode(expectedUpdatedAt, forKey: .expectedUpdatedAt)
        }
    }
}

nonisolated struct TeacherAttendanceReceipt: Decodable, Sendable {
    let enrollmentId: String
    let status: TeacherAttendanceStatus
    let note: String?
    let updatedAt: String
}

nonisolated protocol TeacherAttendanceRepository: Sendable {
    func load(schoolID: String, assignmentID: String, date: String) async throws -> TeacherAttendanceBook
    func save(schoolID: String, write: TeacherAttendanceWrite) async throws -> [TeacherAttendanceReceipt]
}

nonisolated struct TeacherAttendanceRemoteRepository: TeacherAttendanceRepository {
    let httpClient: any HTTPClient
    let authenticationRepository: any AuthenticationRepository

    func load(schoolID: String, assignmentID: String, date: String) async throws -> TeacherAttendanceBook {
        guard !schoolID.isEmpty, UUID(uuidString: assignmentID) != nil else { throw HTTPClientError.invalidResponse }
        let token = try await authenticationRepository.validAccessToken()
        let book = try await httpClient.send(
            APIRequest(path: "teacher-portal/attendance/mobile", method: .get, bearerToken: token,
                       headers: ["X-School-Id": schoolID],
                       queryItems: [URLQueryItem(name: "teachingAssignmentId", value: assignmentID),
                                    URLQueryItem(name: "date", value: date)]),
            as: TeacherAttendanceBook.self
        )
        guard book.assignment.id == assignmentID, book.date == date,
              Set(book.students.map(\.id)).count == book.students.count else { throw HTTPClientError.invalidResponse }
        return book
    }

    func save(schoolID: String, write: TeacherAttendanceWrite) async throws -> [TeacherAttendanceReceipt] {
        guard !schoolID.isEmpty else { throw HTTPClientError.invalidResponse }
        let token = try await authenticationRepository.validAccessToken()
        return try await httpClient.send(
            APIRequest(path: "teacher-portal/attendance/mobile", method: .post, body: try JSONEncoder().encode(write),
                       bearerToken: token, headers: ["X-School-Id": schoolID]),
            as: [TeacherAttendanceReceipt].self
        )
    }
}
