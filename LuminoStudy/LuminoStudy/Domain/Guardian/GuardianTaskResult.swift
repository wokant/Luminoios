import Foundation

nonisolated struct GuardianTaskResult: Decodable, Equatable, Sendable {
    let id: String
    let title: String
    let subjectName: String
    let status: String
    let maxScore: String
    let submission: Submission?

    nonisolated struct Submission: Decodable, Equatable, Sendable {
        let grade: Grade?
    }

    nonisolated struct Grade: Decodable, Equatable, Sendable {
        let score: String
        let feedback: String?
    }
}

extension GuardianAcademicRemoteRepository {
    func loadTaskResult(schoolID: String, studentID: String, yearID: String, taskID: String) async throws -> GuardianTaskResult {
        guard !schoolID.isEmpty, !studentID.isEmpty, !yearID.isEmpty, !taskID.isEmpty else {
            throw HTTPClientError.invalidResponse
        }
        let result = try await sendNotificationRequest(
            path: "guardian-portal/mobile/children/\(studentID)/task-details/\(taskID)",
            schoolID: schoolID,
            query: [URLQueryItem(name: "academicYearId", value: yearID)],
            as: GuardianTaskResult.self
        )
        guard result.id == taskID else { throw HTTPClientError.invalidResponse }
        return result
    }
}

extension GuardianContentRepository {
    func loadTaskResult(schoolID: String, studentID: String, yearID: String, taskID: String) async throws -> GuardianTaskResult {
        throw HTTPClientError.invalidResponse
    }
}
