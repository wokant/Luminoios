import Foundation

nonisolated enum PublishedReportAudience: Equatable, Sendable {
    case student
    case guardian(studentID: String)

    var basePath: String {
        switch self {
        case .student: "academic-reports/me/publications"
        case let .guardian(id): "academic-reports/wards/\(id)/publications"
        }
    }
}

nonisolated struct PublishedReportName: Decodable, Equatable, Sendable {
    let id: String
    let name: String
}

nonisolated struct PublishedReportStudent: Decodable, Equatable, Sendable {
    let id: String
    let firstName: String
    let lastName: String
}

nonisolated struct PublishedReportSummary: Decodable, Equatable, Sendable, Identifiable {
    let id: String
    let enrollmentId: String
    let academicPeriodId: String
    let version: Int
    let publishedAt: String
    let student: PublishedReportStudent
    let academicYear: PublishedReportName
    let period: PublishedReportName
    let classroom: PublishedReportName
}

nonisolated struct PublishedReportPage: Decodable, Sendable {
    let items: [PublishedReportSummary]
    let page: Int
    let pages: Int
}

nonisolated struct PublishedReportSubject: Decodable, Sendable {
    let subject: PublishedReportName
    let average: String
    let state: String
}

nonisolated struct PublishedReportContent: Decodable, Sendable {
    let student: PublishedReportStudent
    let academicYear: PublishedReportName
    let period: PublishedReportName
    let classroom: PublishedReportName
    let subjects: [PublishedReportSubject]
}

nonisolated struct PublishedReportDetail: Decodable, Sendable {
    let id: String
    let version: Int
    let content: PublishedReportContent
}

nonisolated struct GuardianDocumentVersion: Decodable, Sendable, Identifiable {
    let id: String
    let version: Int
    let securityState: String
    let reviewState: String
    let availability: String
    let declaredMime: String
}

nonisolated struct GuardianDocument: Decodable, Sendable, Identifiable {
    let id: String
    let requirementAssignment: Assignment?
    let requirement: Requirement?
    let versions: [GuardianDocumentVersion]
    struct Assignment: Decodable, Sendable { let frozenName: String }
    struct Requirement: Decodable, Sendable { let name: String }
}

nonisolated struct GuardianDocumentPage: Decodable, Sendable {
    let items: [GuardianDocument]
    let nextPage: Int?
}

nonisolated struct GuardianEnrollmentReference: Decodable, Sendable, Identifiable {
    let id: String
    let status: String
    let academicYear: PublishedReportName
}

nonisolated protocol PublishedReportsRepository: Sendable {
    func privateReport(schoolID: String, audience: PublishedReportAudience, id: String) async throws -> Data
    func privateDocument(schoolID: String, documentID: String, versionID: String) async throws -> Data
    func reports(schoolID: String, audience: PublishedReportAudience, page: Int) async throws -> PublishedReportPage
    func detail(schoolID: String, audience: PublishedReportAudience, id: String) async throws -> PublishedReportDetail
    func enrollments(schoolID: String, studentID: String) async throws -> [GuardianEnrollmentReference]
    func documents(schoolID: String, enrollmentID: String, page: Int) async throws -> GuardianDocumentPage
    func documentHistory(schoolID: String, documentID: String, page: Int) async throws -> GuardianDocumentHistory
}

nonisolated struct GuardianDocumentHistory: Decodable, Sendable {
    let versions: [GuardianDocumentVersion]
    let nextPage: Int?
}

nonisolated struct RemotePublishedReportsRepository: PublishedReportsRepository {
    let http: any HTTPClient
    let auth: any AuthenticationRepository

    private func read<T: Decodable & Sendable>(_ path: String, schoolID: String, query: [URLQueryItem] = [], as type: T.Type) async throws -> T {
        guard !schoolID.isEmpty else { throw HTTPClientError.invalidResponse }
        return try await http.send(APIRequest(path: path, method: .get,
            bearerToken: try await auth.validAccessToken(), headers: ["X-School-Id": schoolID], queryItems: query), as: type)
    }

    private func bytes(_ path: String, schoolID: String, types: Set<String>) async throws -> Data {
        guard !schoolID.isEmpty, let binary = http as? any PrivateBinaryHTTPClient else { throw HTTPClientError.invalidResponse }
        return try await binary.privateBytes(APIRequest(path: path, method: .get,
            bearerToken: try await auth.validAccessToken(), headers: ["X-School-Id": schoolID]), allowedTypes: types)
    }

    func privateReport(schoolID: String, audience: PublishedReportAudience, id: String) async throws -> Data {
        let path: String
        switch audience {
        case .student: path = "academic-reports/me/publications/\(id)/pdf"
        case let .guardian(studentID): path = "academic-reports/wards/\(studentID)/publications/\(id)/pdf"
        }
        return try await bytes(path, schoolID: schoolID, types: ["application/pdf"])
    }

    func privateDocument(schoolID: String, documentID: String, versionID: String) async throws -> Data {
        try await bytes("secure-documents/documents/\(documentID)/versions/\(versionID)/download",
            schoolID: schoolID, types: ["image/jpeg", "image/png"])
    }

    func reports(schoolID: String, audience: PublishedReportAudience, page: Int) async throws -> PublishedReportPage {
        guard page > 0 else { throw HTTPClientError.invalidResponse }
        let result = try await read(audience.basePath, schoolID: schoolID, query: [URLQueryItem(name: "page", value: String(page))], as: PublishedReportPage.self)
        guard result.page == page else { throw HTTPClientError.invalidResponse }
        if case let .guardian(studentID) = audience, !result.items.allSatisfy({ $0.student.id == studentID }) {
            throw HTTPClientError.invalidResponse
        }
        return result
    }
    func detail(schoolID: String, audience: PublishedReportAudience, id: String) async throws -> PublishedReportDetail {
        let result = try await read("\(audience.basePath)/\(id)", schoolID: schoolID, as: PublishedReportDetail.self)
        guard result.id == id else { throw HTTPClientError.invalidResponse }
        if case let .guardian(studentID) = audience, result.content.student.id != studentID {
            throw HTTPClientError.invalidResponse
        }
        return result
    }
    func enrollments(schoolID: String, studentID: String) async throws -> [GuardianEnrollmentReference] {
        try await read("guardian-portal/children/\(studentID)/enrollments", schoolID: schoolID, as: [GuardianEnrollmentReference].self)
    }
    func documents(schoolID: String, enrollmentID: String, page: Int) async throws -> GuardianDocumentPage {
        try await read("secure-documents/enrollments/\(enrollmentID)/documents", schoolID: schoolID,
            query: [URLQueryItem(name: "page", value: String(page))], as: GuardianDocumentPage.self)
    }
    func documentHistory(schoolID: String, documentID: String, page: Int) async throws -> GuardianDocumentHistory {
        try await read("secure-documents/documents/\(documentID)", schoolID: schoolID,
            query: [URLQueryItem(name: "page", value: String(page))], as: GuardianDocumentHistory.self)
    }
}
