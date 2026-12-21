import Foundation

/// Snapshot-only DTOs contain precisely the fields approved for offline display.
/// Remote DTOs remain unchanged and continue to drive the online experience.
nonisolated struct OfflineSubjectsSnapshot: Codable, Sendable {
    let version: Int
    let items: [OfflineSubjectSnapshotItem]
}

nonisolated struct OfflineSubjectSnapshotItem: Codable, Sendable {
    let id: String
    let name: String
    let code: String?
    let assignmentId: String
    let classroom: OfflineClassroomSnapshot
    let classroomId: String
    let academicYear: OfflineAcademicYearSnapshot
    var iconKey: String? = nil
    var colorKey: String? = nil
}

nonisolated struct OfflineClassroomSnapshot: Codable, Sendable {
    let id: String
    let name: String
    let gradeLevel: String?
}

nonisolated struct OfflineAcademicYearSnapshot: Codable, Sendable {
    let id: String
    let name: String
}

nonisolated struct OfflineScheduleSnapshot: Codable, Sendable {
    let version: Int
    let items: [OfflineScheduleSnapshotItem]
}

nonisolated struct OfflineScheduleSnapshotItem: Codable, Sendable {
    let id: String
    let dayOfWeek: Int
    /// Institution-local civil clock value. Never timezone-converted.
    let startsAt: String
    let endsAt: String
    let teachingAssignmentId: String
    let subject: OfflineScheduleSubjectSnapshot
}

nonisolated struct OfflineScheduleSubjectSnapshot: Codable, Sendable {
    let id: String
    let name: String
    var iconKey: String? = nil
    var colorKey: String? = nil
}

nonisolated enum OfflineSubjectsScheduleCodec {
    private static let schemaVersion = 1

    static func encodeSubjects(_ values: [ApiStudentSubjectResponseDto]) throws -> Data {
        let items = try values.map { value in
            guard isUUID(value.id), isUUID(value.assignmentId), isUUID(value.classroom.id),
                  isUUID(value.classroomId), isUUID(value.academicYear.id) else {
                throw OfflinePersistenceError.invalidSnapshot
            }
            return OfflineSubjectSnapshotItem(
                id: value.id,
                name: try bounded(value.name, maximumCharacters: 120, maximumUTF8Bytes: 480),
                code: try optionalBounded(value.code, maximumCharacters: 30, maximumUTF8Bytes: 120),
                assignmentId: value.assignmentId,
                classroom: OfflineClassroomSnapshot(
                    id: value.classroom.id,
                    name: try bounded(value.classroom.name, maximumCharacters: 100, maximumUTF8Bytes: 400),
                    gradeLevel: try optionalBounded(value.classroom.gradeLevel, maximumCharacters: 50, maximumUTF8Bytes: 200)
                ),
                classroomId: value.classroomId,
                academicYear: OfflineAcademicYearSnapshot(
                    id: value.academicYear.id,
                    name: try bounded(value.academicYear.name, maximumCharacters: 30, maximumUTF8Bytes: 120)
                ),
                iconKey: visualIcon(value.iconKey), colorKey: visualColor(value.colorKey)
            )
        }
        return try encode(OfflineSubjectsSnapshot(version: schemaVersion, items: items))
    }

    static func decodeSubjects(_ payload: Data) throws -> [StudentDashboardSubject] {
        let snapshot = try decode(OfflineSubjectsSnapshot.self, from: payload)
        guard snapshot.version == schemaVersion else { throw OfflinePersistenceError.unsupportedSchema }
        return try snapshot.items.map { item in
            guard isUUID(item.id), isUUID(item.assignmentId), isUUID(item.classroom.id),
                  isUUID(item.classroomId), isUUID(item.academicYear.id) else {
                throw OfflinePersistenceError.invalidSnapshot
            }
            return StudentDashboardSubject(
                assignmentId: item.assignmentId,
                name: try bounded(item.name, maximumCharacters: 120, maximumUTF8Bytes: 480),
                code: try optionalBounded(item.code, maximumCharacters: 30, maximumUTF8Bytes: 120),
                classroomName: try bounded(item.classroom.name, maximumCharacters: 100, maximumUTF8Bytes: 400),
                teacherFirstName: "",
                teacherLastName: "",
                academicYearName: try bounded(item.academicYear.name, maximumCharacters: 30, maximumUTF8Bytes: 120),
                iconKey: visualIcon(item.iconKey), colorKey: visualColor(item.colorKey)
            )
        }
    }

    static func encodeSchedule(_ values: [ApiStudentScheduleDto]) throws -> Data {
        let items = try values.map { value in
            guard isUUID(value.id), isUUID(value.teachingAssignment.id),
                  isUUID(value.teachingAssignment.subject.id),
                  (1...7).contains(Int(value.dayOfWeek)), Double(Int(value.dayOfWeek)) == value.dayOfWeek else {
                throw OfflinePersistenceError.invalidSnapshot
            }
            return OfflineScheduleSnapshotItem(
                id: value.id,
                dayOfWeek: Int(value.dayOfWeek),
                startsAt: try parseWireCivilTime(value.startsAt),
                endsAt: try parseWireCivilTime(value.endsAt),
                teachingAssignmentId: value.teachingAssignment.id,
                subject: OfflineScheduleSubjectSnapshot(
                    id: value.teachingAssignment.subject.id,
                    name: try bounded(value.teachingAssignment.subject.name, maximumCharacters: 120, maximumUTF8Bytes: 480),
                    iconKey: visualIcon(value.teachingAssignment.subject.iconKey), colorKey: visualColor(value.teachingAssignment.subject.colorKey)
                )
            )
        }
        return try encode(OfflineScheduleSnapshot(version: schemaVersion, items: items))
    }

    static func decodeSchedule(_ payload: Data) throws -> [StudentDashboardScheduleEntry] {
        let snapshot = try decode(OfflineScheduleSnapshot.self, from: payload)
        guard snapshot.version == schemaVersion else { throw OfflinePersistenceError.unsupportedSchema }
        return try snapshot.items.map { item in
            guard isUUID(item.id), isUUID(item.teachingAssignmentId), isUUID(item.subject.id),
                  (1...7).contains(item.dayOfWeek), isStrictCivilTime(item.startsAt), isStrictCivilTime(item.endsAt) else {
                throw OfflinePersistenceError.invalidSnapshot
            }
            return StudentDashboardScheduleEntry(
                dayOfWeek: Double(item.dayOfWeek),
                startsAt: item.startsAt,
                endsAt: item.endsAt,
                room: nil,
                classroomName: "",
                subjectName: try bounded(item.subject.name, maximumCharacters: 120, maximumUTF8Bytes: 480),
                teacherFirstName: "",
                teacherLastName: "",
                iconKey: visualIcon(item.subject.iconKey), colorKey: visualColor(item.subject.colorKey)
            )
        }
    }

    private static func visualIcon(_ value: String?) -> String? {
        guard let value, ["book-open", "calculator", "flask", "globe", "music", "palette", "code", "dumbbell", "leaf", "monitor"].contains(value) else { return nil }
        return value
    }

    private static func visualColor(_ value: String?) -> String? {
        guard let value, ["slate", "blue", "teal", "violet", "amber", "rose", "green", "yellow", "indigo"].contains(value) else { return nil }
        return value
    }

    /// Prisma SQL TIME is serialized by the confirmed synthetic Backend as an ISO
    /// UTC epoch anchor. This maps the clock fields directly; it does not convert zones.
    static func parseWireCivilTime(_ value: String) throws -> String {
        guard let match = value.range(
            of: "^1970-01-01T((?:[01][0-9]|2[0-3]):[0-5][0-9]:[0-5][0-9])\\.000Z$",
            options: .regularExpression
        ) else { throw OfflinePersistenceError.invalidSnapshot }
        let matched = String(value[match])
        guard let timeStart = matched.firstIndex(of: "T"), matched.last == "Z" else {
            throw OfflinePersistenceError.invalidSnapshot
        }
        let time = String(matched[matched.index(after: timeStart)..<matched.endIndex]).dropLast()
        let civil = String(time.prefix(8))
        guard isStrictCivilTime(civil) else { throw OfflinePersistenceError.invalidSnapshot }
        return civil
    }

    private static func isStrictCivilTime(_ value: String) -> Bool {
        value.range(of: "^(?:[01][0-9]|2[0-3]):[0-5][0-9]:[0-5][0-9]$", options: .regularExpression) != nil
    }

    private static func bounded(
        _ value: String,
        maximumCharacters: Int,
        maximumUTF8Bytes: Int
    ) throws -> String {
        let bidiControls = CharacterSet(charactersIn: "\u{061C}\u{200E}\u{200F}\u{202A}\u{202B}\u{202C}\u{202D}\u{202E}\u{2066}\u{2067}\u{2068}\u{2069}")
        guard !value.isEmpty,
              value.count <= maximumCharacters,
              value.utf8.count <= maximumUTF8Bytes,
              value == value.precomposedStringWithCanonicalMapping,
              !value.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) || bidiControls.contains($0) }) else {
            throw OfflinePersistenceError.invalidSnapshot
        }
        return value
    }

    private static func optionalBounded(
        _ value: String?,
        maximumCharacters: Int,
        maximumUTF8Bytes: Int
    ) throws -> String? {
        guard let value else { return nil }
        return try bounded(value, maximumCharacters: maximumCharacters, maximumUTF8Bytes: maximumUTF8Bytes)
    }

    private static func isUUID(_ value: String) -> Bool { UUID(uuidString: value) != nil }

    private static func encode<T: Encodable>(_ value: T) throws -> Data {
        do { return try JSONEncoder().encode(value) } catch { throw OfflinePersistenceError.invalidSnapshot }
    }

    private static func decode<T: Decodable>(_ type: T.Type, from payload: Data) throws -> T {
        guard !payload.isEmpty, payload.count <= 1_048_576 else { throw OfflinePersistenceError.invalidSnapshot }
        do { return try JSONDecoder().decode(type, from: payload) } catch { throw OfflinePersistenceError.invalidSnapshot }
    }
}
