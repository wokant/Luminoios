import Foundation

nonisolated struct GuardianChild: Decodable, Equatable, Identifiable, Sendable {
    let studentID: String
    let firstName: String
    let lastName: String

    var id: String { studentID }
    var displayName: String { "\(firstName) \(lastName)" }

    enum CodingKeys: String, CodingKey {
        case studentID = "studentId"
        case firstName
        case lastName
    }
}

nonisolated struct GuardianMobileInstitution: Decodable, Equatable, Sendable {
    let id: String
    let name: String
}

nonisolated struct GuardianMobileContext: Decodable, Equatable, Sendable {
    let institution: GuardianMobileInstitution
    let children: [GuardianChild]
}

nonisolated protocol GuardianContextRepository: Sendable {
    func load(schoolID: String) async throws -> GuardianMobileContext
}

nonisolated struct GuardianContextRemoteRepository: GuardianContextRepository {
    private let httpClient: any HTTPClient
    private let authenticationRepository: any AuthenticationRepository

    init(httpClient: any HTTPClient, authenticationRepository: any AuthenticationRepository) {
        self.httpClient = httpClient
        self.authenticationRepository = authenticationRepository
    }

    func load(schoolID: String) async throws -> GuardianMobileContext {
        guard !schoolID.isEmpty else { throw HTTPClientError.invalidResponse }
        let token = try await authenticationRepository.validAccessToken()
        let context = try await httpClient.send(
            APIRequest(
                path: "guardian-portal/mobile/context",
                method: .get,
                bearerToken: token,
                headers: ["X-School-Id": schoolID]
            ),
            as: GuardianMobileContext.self
        )
        guard context.institution.id == schoolID,
              context.children.allSatisfy({ !$0.studentID.isEmpty && !$0.firstName.isEmpty && !$0.lastName.isEmpty }),
              Set(context.children.map(\.studentID)).count == context.children.count else {
            throw HTTPClientError.decoding
        }
        return context
    }
}
