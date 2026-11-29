import Foundation

nonisolated struct MobileLoginRequestDTO: Encodable, Sendable {
    let email: String
    let password: String
}

nonisolated struct RefreshRequestDTO: Encodable, Sendable {
    let refreshToken: String
}

nonisolated enum MobileSessionScopeDTO: String, Decodable, Sendable {
    case mobile = "MOBILE"
    case web = "WEB"
}

nonisolated struct MobileLoginResponseDTO: Decodable, Sendable {
    let accessToken: String
    let refreshToken: String
    let expiresIn: String
    let sessionScope: MobileSessionScopeDTO
}

nonisolated struct RefreshResponseDTO: Decodable, Sendable {
    let accessToken: String
    let refreshToken: String
    let expiresIn: String
    let sessionId: String
    let sessionScope: MobileSessionScopeDTO
}

nonisolated struct AuthMeResponseDTO: Decodable, Sendable {
    let id: String
    let email: String
    let firstName: String
    let lastName: String
    let phone: String?
    let status: String
    let memberships: [SessionMembershipDTO]
    let userRoles: [SessionRoleDTO]

    func makeSnapshot(expiresIn: String) throws -> AuthenticatedUserSnapshot {
        guard status == "ACTIVE" else {
            throw AuthenticationError.unauthorized
        }

        let mappedMemberships = memberships.map(\.domainModel)
        guard mappedMemberships.allSatisfy({
            $0.status == "ACTIVE" && $0.school.isActive && $0.schoolId == $0.school.id
        }) else {
            throw AuthenticationError.invalidSessionScope
        }

        let mappedRoles = try userRoles.map { try $0.domainModel }
        guard mappedRoles.allSatisfy({ role in
            mappedMemberships.contains(where: { $0.schoolId == role.schoolId })
        }) else {
            throw AuthenticationError.invalidSessionScope
        }

        return AuthenticatedUserSnapshot(
            profile: MobileUserProfile(
                id: id,
                email: email,
                firstName: firstName,
                lastName: lastName,
                phone: phone,
                status: status
            ),
            memberships: mappedMemberships,
            roles: mappedRoles,
            expiresIn: expiresIn
        )
    }
}

nonisolated struct SessionMembershipDTO: Decodable, Sendable {
    let schoolId: String
    let status: String
    let school: SessionSchoolDTO

    var domainModel: MobileMembership {
        MobileMembership(schoolId: schoolId, status: status, school: school.domainModel)
    }
}

nonisolated struct SessionSchoolDTO: Decodable, Sendable {
    let id: String
    let name: String
    let isActive: Bool

    var domainModel: MobileSchool {
        MobileSchool(id: id, name: name, isActive: isActive)
    }
}

nonisolated struct SessionRoleDTO: Decodable, Sendable {
    let role: String
    let schoolId: String?

    var domainModel: MobileRoleAssignment {
        get throws {
            guard let mobileRole = MobileRole(rawValue: role), let schoolId else {
                throw AuthenticationError.invalidSessionScope
            }
            return MobileRoleAssignment(role: mobileRole, schoolId: schoolId)
        }
    }
}
