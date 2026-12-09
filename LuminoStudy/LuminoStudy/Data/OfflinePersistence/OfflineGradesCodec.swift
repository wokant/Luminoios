import Foundation

/// The encrypted Grades snapshot has a dedicated schema so remote DTO fields that
/// are not approved for offline use can never be encoded accidentally.
nonisolated struct OfflineGradesSnapshot: Codable, Sendable {
    let version: Int
    let periods: [OfflineGradePeriod]
    let items: [OfflineGradeItem]
    let summaries: [OfflineGradeSummary]
}

nonisolated struct OfflineGradePeriod: Codable, Sendable {
    let id: String
    let name: String
    let startsOn: String
    let endsOn: String
    let isClosed: Bool
}

nonisolated struct OfflineGradeItem: Codable, Sendable {
    let id: String
    let score: String?
    let assessmentId: String
    let weight: String?
    let maxScore: String?
    let periodId: String
    let periodName: String
    let subjectId: String
    let subjectName: String
    let subjectCode: String?
}

nonisolated struct OfflineGradeSummary: Codable, Sendable {
    let periodId: String
    let period: String
    let weightedAverage: String
}

nonisolated enum OfflineGradesCodec {
    private static let schemaVersion = 1

    static func encode(_ response: ApiStudentGradesResponseDto) throws -> Data {
        try encode(response, filters: nil)
    }

    static func encode(_ response: ApiStudentGradesResponseDto, filters: [String: String]) throws -> Data {
        let requiredKeys: Set<String> = ["academicYearId", "academicPeriodId"]
        guard Set(filters.keys) == requiredKeys,
              requiredKeys.allSatisfy({ filters[$0].flatMap(UUID.init(uuidString:)) != nil }) else {
            throw OfflinePersistenceError.invalidSnapshot
        }
        return try encode(response, filters: Optional(filters))
    }

    private static func encode(
        _ response: ApiStudentGradesResponseDto,
        filters: [String: String]?
    ) throws -> Data {
        let selectedYear = filters?["academicYearId"]?.lowercased()
        let selectedPeriod = filters?["academicPeriodId"]?.lowercased()
        if let selectedYear,
           [response.academicYear?.id, response.enrollment?.academicYear.id].compactMap({ $0 }).contains(where: { $0.lowercased() != selectedYear }) {
            throw OfflinePersistenceError.invalidSnapshot
        }

        let rawPeriods = response.periods.filter { selectedPeriod == nil || $0.id.lowercased() == selectedPeriod }
        guard selectedPeriod == nil || rawPeriods.count == 1 else { throw OfflinePersistenceError.invalidSnapshot }
        let rawItems = response.items.filter { item in
            (selectedYear == nil || item.enrollment.academicYear.id.lowercased() == selectedYear)
                && (selectedPeriod == nil || item.assessment.academicPeriod.id.lowercased() == selectedPeriod)
        }
        let rawSummaries = response.summary.filter { selectedPeriod == nil || $0.periodId.lowercased() == selectedPeriod }

        let periods = try rawPeriods.map { period in
            guard isUUID(period.id) else { throw OfflinePersistenceError.invalidSnapshot }
            return OfflineGradePeriod(
                id: period.id.lowercased(),
                name: try bounded(period.name, maximumCharacters: 50, maximumUTF8Bytes: 200),
                startsOn: try civilDate(period.startsOn),
                endsOn: try civilDate(period.endsOn),
                isClosed: period.isClosed
            )
        }
        let periodIDs = Set(periods.map(\.id))
        let items = try rawItems.map { item in
            let period = item.assessment.academicPeriod
            let subject = item.assessment.teachingAssignment.subject
            guard isUUID(item.id), isUUID(item.assessment.id),
                  isUUID(period.id), isUUID(subject.id), periodIDs.contains(period.id.lowercased()) else {
                throw OfflinePersistenceError.invalidSnapshot
            }
            return OfflineGradeItem(
                id: item.id.lowercased(),
                score: try optionalDecimal(item.score, precision: 8, scale: 2),
                assessmentId: item.assessment.id.lowercased(),
                weight: try optionalDecimal(item.assessment.weight, precision: 5, scale: 2),
                maxScore: try optionalDecimal(item.assessment.maxScore, precision: 8, scale: 2),
                periodId: period.id.lowercased(),
                periodName: try bounded(period.name, maximumCharacters: 50, maximumUTF8Bytes: 200),
                subjectId: subject.id.lowercased(),
                subjectName: try bounded(subject.name, maximumCharacters: 120, maximumUTF8Bytes: 480),
                subjectCode: try optionalBounded(subject.code, maximumCharacters: 30, maximumUTF8Bytes: 120)
            )
        }
        let summaries = try rawSummaries.map { summary in
            guard isUUID(summary.periodId), periodIDs.contains(summary.periodId.lowercased()) else {
                throw OfflinePersistenceError.invalidSnapshot
            }
            return OfflineGradeSummary(
                periodId: summary.periodId.lowercased(),
                period: try bounded(summary.period, maximumCharacters: 50, maximumUTF8Bytes: 200),
                weightedAverage: try decimal(summary.weightedAverage, precision: 8, scale: 2)
            )
        }
        return try encode(OfflineGradesSnapshot(version: schemaVersion, periods: periods, items: items, summaries: summaries))
    }

    static func decode(
        _ payload: Data,
        downloadedAt: Date,
        isFresh: Bool,
        academicPeriodId: String? = nil
    ) throws -> StudentGrades {
        let snapshot = try decode(OfflineGradesSnapshot.self, from: payload)
        guard snapshot.version == schemaVersion else { throw OfflinePersistenceError.unsupportedSchema }
        let periodIDs = Set(snapshot.periods.map(\.id))
        let periods = try snapshot.periods.map { period in
            guard isUUID(period.id) else { throw OfflinePersistenceError.invalidSnapshot }
            return StudentAcademicPeriod(
                id: period.id.lowercased(),
                name: try bounded(period.name, maximumCharacters: 50, maximumUTF8Bytes: 200),
                startsOn: try civilDate(period.startsOn),
                endsOn: try civilDate(period.endsOn),
                isClosed: period.isClosed
            )
        }
        let items = try snapshot.items.map { item in
            guard isUUID(item.id), isUUID(item.assessmentId), isUUID(item.periodId),
                  isUUID(item.subjectId), periodIDs.contains(item.periodId.lowercased()) else {
                throw OfflinePersistenceError.invalidSnapshot
            }
            return StudentGradeItem(
                id: item.id.lowercased(),
                score: try optionalDecimal(item.score, precision: 8, scale: 2),
                comment: nil,
                maxScore: try optionalDecimal(item.maxScore, precision: 8, scale: 2),
                assessmentName: "",
                periodName: try bounded(item.periodName, maximumCharacters: 50, maximumUTF8Bytes: 200),
                subjectName: try bounded(item.subjectName, maximumCharacters: 120, maximumUTF8Bytes: 480),
                classroomName: "",
                teacherName: "",
                createdAt: "",
                weight: try optionalDecimal(item.weight, precision: 5, scale: 2),
                subjectCode: try optionalBounded(item.subjectCode, maximumCharacters: 30, maximumUTF8Bytes: 120)
            )
        }
        let summaries = try snapshot.summaries.map { summary in
            guard isUUID(summary.periodId), periodIDs.contains(summary.periodId.lowercased()) else {
                throw OfflinePersistenceError.invalidSnapshot
            }
            return StudentDashboardGradeSummary(
                periodId: summary.periodId.lowercased(),
                period: try bounded(summary.period, maximumCharacters: 50, maximumUTF8Bytes: 200),
                weightedAverage: try decimal(summary.weightedAverage, precision: 8, scale: 2)
            )
        }
        return StudentGrades(
            hasActiveEnrollment: true,
            academicYearName: nil,
            periods: periods,
            items: items,
            summaries: summaries,
            isOfflineSnapshot: true,
            offlineSnapshotUpdatedAt: downloadedAt,
            offlineSnapshotIsFresh: isFresh,
            offlineSnapshotPeriodId: academicPeriodId
        )
    }

    private static func civilDate(_ value: String) throws -> String {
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
        return value
    }

    private static func decimal(_ value: String, precision: Int, scale: Int) throws -> String {
        let integerDigits = precision - scale
        let pattern = "^-?[0-9]{1,\(integerDigits)}(?:\\.[0-9]{1,\(scale)})?$"
        guard value.range(of: pattern, options: .regularExpression) != nil else {
            throw OfflinePersistenceError.invalidSnapshot
        }
        return value
    }

    private static func optionalDecimal(_ value: String?, precision: Int, scale: Int) throws -> String? {
        guard let value else { return nil }
        return try decimal(value, precision: precision, scale: scale)
    }

    private static func bounded(_ value: String, maximumCharacters: Int, maximumUTF8Bytes: Int) throws -> String {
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

    private static func optionalBounded(_ value: String?, maximumCharacters: Int, maximumUTF8Bytes: Int) throws -> String? {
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
