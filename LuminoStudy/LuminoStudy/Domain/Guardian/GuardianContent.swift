import Foundation

nonisolated struct GuardianTaskItem: Decodable, Equatable, Identifiable, Sendable {
    let id: String
    let title: String
    let dueAt: String?
    let subjectName: String
    let studentStatus: String

    private enum CodingKeys: String, CodingKey {
        case id, title, dueAt, subjectName
        case studentStatus = "status"
    }
}

nonisolated struct GuardianNewsItem: Decodable, Equatable, Identifiable, Sendable {
    let id: String
    let title: String
    let content: String
    let publishedAt: String?
}

nonisolated struct GuardianEventItem: Decodable, Equatable, Identifiable, Sendable {
    let id: String
    let title: String
    let description: String?
    let startsAt: String
    let endsAt: String
    let location: String?
}

nonisolated struct GuardianContentResponse<Item: Decodable & Equatable & Sendable>: Decodable, Equatable, Sendable {
    let studentId: String
    let academicYearId: String
    let items: [Item]
}

nonisolated enum GuardianContentFeature: String, CaseIterable, Sendable {
    case tasks, news, events

    var title: String { "guardian_content_" + rawValue }
    var icon: String {
        switch self {
        case .tasks: "checklist"
        case .news: "newspaper"
        case .events: "calendar"
        }
    }
}

nonisolated enum GuardianContentPayload: Equatable, Sendable {
    case tasks(GuardianContentResponse<GuardianTaskItem>)
    case news(GuardianContentResponse<GuardianNewsItem>)
    case events(GuardianContentResponse<GuardianEventItem>)

    var scope: (String, String) {
        switch self {
        case let .tasks(value): (value.studentId, value.academicYearId)
        case let .news(value): (value.studentId, value.academicYearId)
        case let .events(value): (value.studentId, value.academicYearId)
        }
    }
}

nonisolated protocol GuardianContentRepository: Sendable {
    func loadContent(feature: GuardianContentFeature, schoolID: String, studentID: String, academicYearID: String) async throws -> GuardianContentPayload
    func loadTaskResult(schoolID: String, studentID: String, yearID: String, taskID: String) async throws -> GuardianTaskResult
}

extension GuardianAcademicRemoteRepository: GuardianContentRepository {
    func loadContent(feature: GuardianContentFeature, schoolID: String, studentID: String, academicYearID: String) async throws -> GuardianContentPayload {
        try await sendContent(feature: feature, schoolID: schoolID, studentID: studentID, academicYearID: academicYearID)
    }
}
