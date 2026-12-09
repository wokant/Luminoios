import Foundation

/// Explicit allowlist for encrypted Attendance snapshots. API-only and personal
/// fields (notes, teacher, enrollment/student) are intentionally not represented.
nonisolated struct OfflineAttendanceSnapshot: Codable, Sendable {
    let version: Int
    let periods: [OfflineAttendancePeriod]
    let items: [OfflineAttendanceItem]
    let summary: OfflineAttendanceSummary
}

nonisolated struct OfflineAttendancePeriod: Codable, Sendable {
    let id: String
    let name: String
    let startsOn: String
    let endsOn: String
    let isClosed: Bool
}

nonisolated struct OfflineAttendanceItem: Codable, Sendable {
    let id: String
    let attendanceDate: String
    let status: String
    let subjectId: String
    let subjectName: String
}

nonisolated struct OfflineAttendanceSummary: Codable, Sendable {
    let total: Double
    let present: Double
    let absent: Double
    let late: Double
    let justified: Double
    let attendancePercentage: Double?
}

nonisolated enum OfflineAttendanceCodec {
    private static let schemaVersion = 1
    private static let allowedStatuses: Set<String> = ["PRESENT", "ABSENT", "LATE", "JUSTIFIED"]

    static func encode(_ response: ApiStudentAttendanceResponseDto, filters: [String: String]) throws -> Data {
        let requiredKeys: Set<String> = ["academicYearId", "academicPeriodId"]
        guard Set(filters.keys) == requiredKeys,
              requiredKeys.allSatisfy({ filters[$0].flatMap(UUID.init(uuidString:)) != nil }) else {
            throw OfflinePersistenceError.invalidSnapshot
        }
        let yearID = filters["academicYearId"]!.lowercased()
        let periodID = filters["academicPeriodId"]!.lowercased()
        if let responseYear = response.academicYear?.id ?? response.enrollment?.academicYear.id,
           responseYear.lowercased() != yearID {
            throw OfflinePersistenceError.invalidSnapshot
        }
        let selectedPeriods = response.periods.filter { $0.id.lowercased() == periodID }
        guard selectedPeriods.count == 1 else { throw OfflinePersistenceError.invalidSnapshot }
        let period = try map(selectedPeriods[0])
        let items = try response.items.map { item -> OfflineAttendanceItem in
            guard isUUID(item.id), isUUID(item.teachingAssignment.id),
                  isUUID(item.teachingAssignment.subject.id),
                  Self.allowedStatuses.contains(item.status) else {
                throw OfflinePersistenceError.invalidSnapshot
            }
            return OfflineAttendanceItem(
                id: item.id.lowercased(),
                attendanceDate: try civilDate(item.attendanceDate),
                status: item.status,
                subjectId: item.teachingAssignment.subject.id.lowercased(),
                subjectName: try bounded(item.teachingAssignment.subject.name, maximumCharacters: 120, maximumUTF8Bytes: 480)
            )
        }
        let summary = response.summary
        guard [summary.total, summary.present, summary.absent, summary.late, summary.justified].allSatisfy({ $0.isFinite && $0 >= 0 }),
              summary.attendancePercentage.map({ $0.isFinite && (0...100).contains($0) }) ?? true else {
            throw OfflinePersistenceError.invalidSnapshot
        }
        return try encode(OfflineAttendanceSnapshot(
            version: schemaVersion,
            periods: [period],
            items: items,
            summary: OfflineAttendanceSummary(
                total: summary.total,
                present: summary.present,
                absent: summary.absent,
                late: summary.late,
                justified: summary.justified,
                attendancePercentage: summary.attendancePercentage
            )
        ))
    }

    static func decode(_ payload: Data, downloadedAt: Date, isFresh: Bool, academicPeriodId: String) throws -> StudentAttendance {
        let snapshot = try decode(OfflineAttendanceSnapshot.self, from: payload)
        guard snapshot.version == schemaVersion, snapshot.periods.count == 1,
              isUUID(academicPeriodId), snapshot.periods[0].id == academicPeriodId.lowercased() else {
            throw OfflinePersistenceError.unsupportedSchema
        }
        let period = try map(snapshot.periods[0])
        let items = try snapshot.items.map { item -> StudentAttendanceItem in
            guard isUUID(item.id), isUUID(item.subjectId), allowedStatuses.contains(item.status) else {
                throw OfflinePersistenceError.invalidSnapshot
            }
            return StudentAttendanceItem(
                id: item.id.lowercased(),
                attendanceDate: try civilDate(item.attendanceDate),
                status: item.status,
                note: nil,
                subjectName: try bounded(item.subjectName, maximumCharacters: 120, maximumUTF8Bytes: 480),
                teacherName: ""
            )
        }
        let summary = snapshot.summary
        guard [summary.total, summary.present, summary.absent, summary.late, summary.justified].allSatisfy({ $0.isFinite && $0 >= 0 }),
              summary.attendancePercentage.map({ $0.isFinite && (0...100).contains($0) }) ?? true else {
            throw OfflinePersistenceError.invalidSnapshot
        }
        return StudentAttendance(
            hasActiveEnrollment: true,
            academicYearName: nil,
            periods: [period],
            items: items,
            summary: StudentAttendanceSummary(
                total: summary.total,
                present: summary.present,
                absent: summary.absent,
                late: summary.late,
                justified: summary.justified,
                attendancePercentage: summary.attendancePercentage
            ),
            isOfflineSnapshot: true,
            offlineSnapshotUpdatedAt: downloadedAt,
            offlineSnapshotIsFresh: isFresh,
            offlineSnapshotPeriodId: academicPeriodId.lowercased()
        )
    }

    private static func map(_ period: ApiStudentGradeAcademicPeriodDto) throws -> OfflineAttendancePeriod {
        guard isUUID(period.id) else { throw OfflinePersistenceError.invalidSnapshot }
        return OfflineAttendancePeriod(
            id: period.id.lowercased(),
            name: try bounded(period.name, maximumCharacters: 50, maximumUTF8Bytes: 200),
            startsOn: try periodCivilDate(period.startsOn),
            endsOn: try periodCivilDate(period.endsOn),
            isClosed: period.isClosed
        )
    }

    private static func map(_ period: OfflineAttendancePeriod) throws -> StudentAcademicPeriod {
        guard isUUID(period.id) else { throw OfflinePersistenceError.invalidSnapshot }
        return StudentAcademicPeriod(
            id: period.id.lowercased(),
            name: try bounded(period.name, maximumCharacters: 50, maximumUTF8Bytes: 200),
            startsOn: try periodCivilDate(period.startsOn),
            endsOn: try periodCivilDate(period.endsOn),
            isClosed: period.isClosed
        )
    }

    private static func civilDate(_ value: String) throws -> String {
        let dateOnly = value.range(of: "^[0-9]{4}-[0-9]{2}-[0-9]{2}$", options: .regularExpression) != nil
        let timestamp = value.range(of: "^[0-9]{4}-[0-9]{2}-[0-9]{2}T00:00:00(?:\\.0+)?Z$", options: .regularExpression) != nil
        guard dateOnly || timestamp else { throw OfflinePersistenceError.invalidSnapshot }
        let dateText = String(value.prefix(10))
        let validator = DateFormatter()
        validator.locale = Locale(identifier: "en_US_POSIX")
        validator.calendar = Calendar(identifier: .gregorian)
        validator.timeZone = TimeZone(secondsFromGMT: 0)
        validator.dateFormat = "yyyy-MM-dd"
        validator.isLenient = false
        guard validator.date(from: dateText) != nil else { throw OfflinePersistenceError.invalidSnapshot }
        return dateText
    }

    private static func periodCivilDate(_ value: String) throws -> String {
        let dateOnly = value.range(of: "^[0-9]{4}-[0-9]{2}-[0-9]{2}$", options: .regularExpression) != nil
        let timestamp = value.range(
            of: "^[0-9]{4}-[0-9]{2}-[0-9]{2}T(?:[01][0-9]|2[0-3]):[0-5][0-9]:[0-5][0-9](?:\\.[0-9]{1,9})?Z$",
            options: .regularExpression
        ) != nil
        guard dateOnly || timestamp else { throw OfflinePersistenceError.invalidSnapshot }
        let dateText = String(value.prefix(10))
        let validator = DateFormatter()
        validator.locale = Locale(identifier: "en_US_POSIX")
        validator.calendar = Calendar(identifier: .gregorian)
        validator.timeZone = TimeZone(secondsFromGMT: 0)
        validator.dateFormat = "yyyy-MM-dd"
        validator.isLenient = false
        guard validator.date(from: dateText) != nil else { throw OfflinePersistenceError.invalidSnapshot }
        if timestamp {
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = value.contains(".") ? [.withInternetDateTime, .withFractionalSeconds] : [.withInternetDateTime]
            guard formatter.date(from: value) != nil else { throw OfflinePersistenceError.invalidSnapshot }
        }
        return dateText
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

    private static func isUUID(_ value: String) -> Bool { UUID(uuidString: value) != nil }
    private static func encode<T: Encodable>(_ value: T) throws -> Data {
        do { return try JSONEncoder().encode(value) } catch { throw OfflinePersistenceError.invalidSnapshot }
    }
    private static func decode<T: Decodable>(_ type: T.Type, from payload: Data) throws -> T {
        do { return try JSONDecoder().decode(type, from: payload) } catch { throw OfflinePersistenceError.invalidSnapshot }
    }
}
