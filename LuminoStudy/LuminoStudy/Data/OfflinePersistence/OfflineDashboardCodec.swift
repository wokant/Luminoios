import Foundation

/// Dashboard has a deliberately partial schema. Personal profile data, titles,
/// schedule wire times and sections owned by other module snapshots are absent.
nonisolated struct OfflineDashboardSnapshot: Codable, Sendable {
    let version: Int
    let enrollments: [OfflineDashboardEnrollment]
    let tasks: [OfflineDashboardTask]
    let events: [OfflineDashboardEvent]
    let summaries: [OfflineDashboardSummary]
}

nonisolated struct OfflineDashboardEnrollment: Codable, Sendable {
    let academicYearId: String
    let academicYearName: String
    let classroomName: String
    let gradeLevel: String?
}

nonisolated struct OfflineDashboardTask: Codable, Sendable {
    let id: String
    let dueAt: String?
    let status: String
    let studentStatus: String
    let academicPeriodId: String
    let academicPeriodName: String
}

nonisolated struct OfflineDashboardEvent: Codable, Sendable {
    let id: String
    let startsAt: String
    let endsAt: String
}

nonisolated struct OfflineDashboardSummary: Codable, Sendable {
    let periodId: String
    let period: String
    let weightedAverage: String
}

nonisolated enum OfflineDashboardCodec {
    private static let schemaVersion = 1

    static func encode(_ response: ApiStudentDashboardResponseDto, filters: [String: String]) throws -> Data {
        guard Set(filters.keys).isSubset(of: ["academicYearId"]),
              filters.values.allSatisfy({ isUUID($0) }) else {
            throw OfflinePersistenceError.invalidSnapshot
        }
        let selectedYear = filters["academicYearId"]?.lowercased()
        let enrollments = try response.enrollments
            .filter { selectedYear == nil || $0.academicYear.id.lowercased() == selectedYear }
            .map { enrollment in
                guard isUUID(enrollment.academicYear.id) else { throw OfflinePersistenceError.invalidSnapshot }
                return OfflineDashboardEnrollment(
                    academicYearId: enrollment.academicYear.id.lowercased(),
                    academicYearName: try bounded(enrollment.academicYear.name, maximumCharacters: 30, maximumUTF8Bytes: 120),
                    classroomName: try bounded(enrollment.classroom.name, maximumCharacters: 100, maximumUTF8Bytes: 400),
                    gradeLevel: try optionalBounded(enrollment.classroom.gradeLevel, maximumCharacters: 50, maximumUTF8Bytes: 200)
                )
            }
        let tasks = try response.tasks.map { task in
            guard isUUID(task.id), isUUID(task.academicPeriod.id),
                  validStatus(task.status), validStatus(task.studentStatus) else {
                throw OfflinePersistenceError.invalidSnapshot
            }
            return OfflineDashboardTask(
                id: task.id.lowercased(),
                dueAt: try optionalInstant(task.dueAt),
                status: task.status,
                studentStatus: task.studentStatus,
                academicPeriodId: task.academicPeriod.id.lowercased(),
                academicPeriodName: try bounded(task.academicPeriod.name, maximumCharacters: 50, maximumUTF8Bytes: 200)
            )
        }
        let events = try response.events.map { event in
            guard isUUID(event.id) else { throw OfflinePersistenceError.invalidSnapshot }
            return OfflineDashboardEvent(
                id: event.id.lowercased(),
                startsAt: try instant(event.startsAt),
                endsAt: try instant(event.endsAt)
            )
        }
        let summaries = try response.summary.map { summary in
            guard isUUID(summary.periodId) else { throw OfflinePersistenceError.invalidSnapshot }
            return OfflineDashboardSummary(
                periodId: summary.periodId.lowercased(),
                period: try bounded(summary.period, maximumCharacters: 50, maximumUTF8Bytes: 200),
                weightedAverage: try decimal(summary.weightedAverage)
            )
        }
        return try encode(OfflineDashboardSnapshot(
            version: schemaVersion,
            enrollments: enrollments,
            tasks: tasks,
            events: events,
            summaries: summaries
        ))
    }

    static func decode(_ payload: Data, downloadedAt: Date, isFresh: Bool) throws -> StudentDashboard {
        let snapshot = try JSONDecoder().decode(OfflineDashboardSnapshot.self, from: payload)
        guard snapshot.version == schemaVersion else { throw OfflinePersistenceError.unsupportedSchema }
        let enrollments = try snapshot.enrollments.map { item in
            guard isUUID(item.academicYearId) else { throw OfflinePersistenceError.invalidSnapshot }
            return StudentDashboardEnrollment(
                academicYearName: try bounded(item.academicYearName, maximumCharacters: 30, maximumUTF8Bytes: 120),
                isCurrentAcademicYear: false,
                classroomName: try bounded(item.classroomName, maximumCharacters: 100, maximumUTF8Bytes: 400),
                gradeLevel: try optionalBounded(item.gradeLevel, maximumCharacters: 50, maximumUTF8Bytes: 200),
                subjectCount: 0
            )
        }
        let tasks = try snapshot.tasks.map { item in
            guard isUUID(item.id), isUUID(item.academicPeriodId),
                  validStatus(item.status), validStatus(item.studentStatus) else {
                throw OfflinePersistenceError.invalidSnapshot
            }
            return StudentDashboardTask(
                id: item.id,
                title: "",
                description: nil,
                createdAt: "",
                dueAt: try optionalInstant(item.dueAt),
                maxScore: "",
                status: item.status,
                studentStatus: item.studentStatus,
                academicPeriodName: try bounded(item.academicPeriodName, maximumCharacters: 50, maximumUTF8Bytes: 200),
                subjectName: "",
                classroomName: "",
                teacherFirstName: "",
                teacherLastName: "",
                submissionStatus: nil,
                submittedAt: nil
            )
        }
        let events = try snapshot.events.map { item in
            guard isUUID(item.id) else { throw OfflinePersistenceError.invalidSnapshot }
            return StudentDashboardEvent(
                id: item.id,
                title: "",
                description: nil,
                startsAt: try instant(item.startsAt),
                endsAt: try instant(item.endsAt),
                location: nil,
                audiences: []
            )
        }
        let summaries = try snapshot.summaries.map { item in
            guard isUUID(item.periodId) else { throw OfflinePersistenceError.invalidSnapshot }
            return StudentDashboardGradeSummary(
                periodId: item.periodId,
                period: try bounded(item.period, maximumCharacters: 50, maximumUTF8Bytes: 200),
                weightedAverage: try decimal(item.weightedAverage)
            )
        }
        return StudentDashboard(
            student: StudentDashboardProfile(firstName: "", lastName: "", schoolName: "", isActive: false),
            enrollments: enrollments,
            subjects: [],
            schedule: [],
            tasks: tasks,
            events: events,
            grades: [],
            gradeSummaries: summaries,
            isPartialOfflineSnapshot: true,
            offlineSnapshotUpdatedAt: downloadedAt,
            offlineSnapshotIsFresh: isFresh
        )
    }

    private static func instant(_ value: String) throws -> String {
        let pattern = "^[0-9]{4}-[0-9]{2}-[0-9]{2}T(?:[01][0-9]|2[0-3]):[0-5][0-9]:[0-5][0-9](?:\\.[0-9]{1,9})?(?:Z|[+-](?:[01][0-9]|2[0-3]):[0-5][0-9])$"
        guard value.range(of: pattern, options: .regularExpression) != nil,
              ISO8601DateFormatter().date(from: value) != nil else {
            throw OfflinePersistenceError.invalidSnapshot
        }
        return value
    }

    private static func optionalInstant(_ value: String?) throws -> String? {
        guard let value else { return nil }
        return try instant(value)
    }

    private static func validStatus(_ value: String) -> Bool {
        value.range(of: "^[A-Z][A-Z0-9_]{0,31}$", options: .regularExpression) != nil
    }

    private static func decimal(_ value: String) throws -> String {
        guard value.range(of: "^-?[0-9]{1,6}(?:\\.[0-9]{1,2})?$", options: .regularExpression) != nil else {
            throw OfflinePersistenceError.invalidSnapshot
        }
        return value
    }

    private static func bounded(_ value: String, maximumCharacters: Int, maximumUTF8Bytes: Int) throws -> String {
        let bidiControls = CharacterSet(charactersIn: "\u{061C}\u{200E}\u{200F}\u{202A}\u{202B}\u{202C}\u{202D}\u{202E}\u{2066}\u{2067}\u{2068}\u{2069}")
        guard !value.isEmpty, value.count <= maximumCharacters, value.utf8.count <= maximumUTF8Bytes,
              value == value.precomposedStringWithCanonicalMapping,
              !value.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) || bidiControls.contains($0) }) else {
            throw OfflinePersistenceError.invalidSnapshot
        }
        return value
    }

    private static func optionalBounded(_ value: String?, maximumCharacters: Int, maximumUTF8Bytes: Int) throws -> String? {
        guard let value else { return nil }
        return try bounded(value, maximumCharacters: maximumCharacters, maximumUTF8Bytes: maximumUTF8Bytes)
    }

    private static func isUUID(_ value: String) -> Bool { UUID(uuidString: value) != nil }

    private static func encode<T: Encodable>(_ value: T) throws -> Data {
        do { return try JSONEncoder().encode(value) } catch { throw OfflinePersistenceError.invalidSnapshot }
    }
}
