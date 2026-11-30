import Foundation

nonisolated struct PortalContext: Codable, Equatable, Hashable, Sendable {
    let profileID: String
    let schoolID: String
    let role: MobileRole

    init(profileID: String, schoolID: String, role: MobileRole) {
        self.profileID = profileID
        self.schoolID = schoolID
        self.role = role
    }
}

nonisolated struct AuthorizedInstitutionContext: Equatable, Identifiable, Sendable {
    let membership: MobileMembership
    let roles: [MobileRole]

    var id: String { membership.schoolId }
    var school: MobileSchool { membership.school }
}

nonisolated enum AuthorizedPortalContexts {
    static func institutions(in snapshot: AuthenticatedUserSnapshot) -> [AuthorizedInstitutionContext] {
        snapshot.memberships
            .filter {
                $0.status == "ACTIVE"
                    && $0.school.isActive
                    && $0.schoolId == $0.school.id
            }
            .compactMap { membership in
                let roles = Array(Set(snapshot.roles
                    .filter { $0.schoolId == membership.schoolId }
                    .map(\.role)))
                    .sorted { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
                guard !roles.isEmpty else { return nil }
                return AuthorizedInstitutionContext(membership: membership, roles: roles)
            }
            .sorted {
                $0.school.name.localizedStandardCompare($1.school.name) == .orderedAscending
            }
    }

    static func contains(_ context: PortalContext, in snapshot: AuthenticatedUserSnapshot) -> Bool {
        guard context.profileID == snapshot.profile.id,
              let institution = institutions(in: snapshot).first(where: { $0.id == context.schoolID }) else {
            return false
        }
        return institution.roles.contains(context.role)
    }
}
