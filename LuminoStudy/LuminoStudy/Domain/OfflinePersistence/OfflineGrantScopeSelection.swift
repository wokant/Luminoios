import Foundation

/// Selects a local partition only from scopes whose grants have already passed
/// cryptographic and context validation. Caller-provided filters may narrow, never
/// broaden, the signed authorization.
nonisolated enum OfflineGrantScopeSelection {
    private static let academicFilterKeys: Set<String> = ["academicYearId", "academicPeriodId"]

    static func uniqueFilters(
        from scopes: [OfflineSnapshotScope],
        module: OfflineAcademicModule,
        requestedFilters: [String: String],
        matching hint: PortalContext
    ) -> [String: String]? {
        guard hint.role == .student,
              Set(requestedFilters.keys).isSubset(of: academicFilterKeys),
              requestedFilters.allSatisfy({ UUID(uuidString: $0.value) != nil }) else { return nil }

        let candidates = scopes.filter { scope in
            scope.module == module
                && scope.userID == hint.profileID
                && scope.institutionID == hint.schoolID
                && scope.role == hint.role.rawValue
                && Set(scope.filters.keys) == academicFilterKeys
                && academicFilterKeys.allSatisfy({ scope.filters[$0].flatMap(UUID.init(uuidString:)) != nil })
                && requestedFilters.allSatisfy { scope.filters[$0.key] == $0.value.lowercased() }
        }
        guard candidates.count == 1 else { return nil }
        return candidates.first?.filters
    }
}
