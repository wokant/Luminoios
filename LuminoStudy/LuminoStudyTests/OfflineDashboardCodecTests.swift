import Foundation
import Testing
@testable import LuminoStudy

@Suite
struct OfflineDashboardCodecTests {
    @Test
    func snapshotContainsOnlyApprovedPartialDashboardFields() throws {
        let response = try JSONDecoder().decode(ApiStudentDashboardResponseDto.self, from: Data(dashboardJSON.utf8))
        let payload = try OfflineDashboardCodec.encode(response, filters: ["academicYearId": yearID])
        let serialized = try #require(String(data: payload, encoding: .utf8))

        #expect(serialized.contains("Synthetic 2026"))
        #expect(serialized.contains("Synthetic 9A"))
        #expect(serialized.contains("TURNED_IN"))
        #expect(serialized.contains("2026-12-10T15:00:00Z"))
        #expect(!serialized.contains("Private Student"))
        #expect(!serialized.contains("Synthetic School"))
        #expect(!serialized.contains("Teacher Private"))
        #expect(!serialized.contains("Private task title"))
        #expect(!serialized.contains("Private event title"))
        #expect(!serialized.contains("Private event location"))
        #expect(!serialized.contains("08:00"))
        #expect(!serialized.contains("Private room"))

        let dashboard = try OfflineDashboardCodec.decode(
            payload,
            downloadedAt: Date(timeIntervalSince1970: 1_800_000_000),
            isFresh: false
        )
        #expect(dashboard.isPartialOfflineSnapshot)
        #expect(dashboard.student.firstName.isEmpty)
        #expect(dashboard.student.lastName.isEmpty)
        #expect(dashboard.student.schoolName.isEmpty)
        #expect(dashboard.subjects.isEmpty)
        #expect(dashboard.schedule.isEmpty)
        #expect(dashboard.grades.isEmpty)
        #expect(dashboard.enrollments.count == 1)
        #expect(dashboard.tasks.count == 1)
        #expect(dashboard.tasks[0].title.isEmpty)
        #expect(dashboard.tasks[0].subjectName.isEmpty)
        #expect(dashboard.events.count == 1)
        #expect(dashboard.events[0].title.isEmpty)
        #expect(dashboard.events[0].location == nil)
        #expect(dashboard.gradeSummaries.count == 1)
        #expect(dashboard.offlineSnapshotIsFresh == false)
    }

    @Test
    func selectedAcademicYearDoesNotPersistOtherYearEnrollment() throws {
        let response = try JSONDecoder().decode(ApiStudentDashboardResponseDto.self, from: Data(dashboardJSON.utf8))
        let payload = try OfflineDashboardCodec.encode(response, filters: ["academicYearId": otherYearID])
        let dashboard = try OfflineDashboardCodec.decode(payload, downloadedAt: Date(), isFresh: true)
        #expect(dashboard.enrollments.isEmpty)
        #expect(dashboard.isPartialOfflineSnapshot)
    }

    @Test
    func invalidEventTimestampFailsClosed() throws {
        let json = dashboardJSON.replacingOccurrences(of: "2026-12-10T15:00:00Z", with: "2026-12-10 15:00")
        let response = try JSONDecoder().decode(ApiStudentDashboardResponseDto.self, from: Data(json.utf8))
        #expect(throws: OfflinePersistenceError.self) {
            try OfflineDashboardCodec.encode(response, filters: ["academicYearId": yearID])
        }
    }

    private static let yearID = "11111111-1111-4111-8111-111111111111"
    private static let otherYearID = "22222222-2222-4222-8222-222222222222"

    private var yearID: String { Self.yearID }
    private var otherYearID: String { Self.otherYearID }

    private var dashboardJSON: String {
        """
        {
          "student":{"firstName":"Private Student","lastName":"Name","isActive":true,"school":{"name":"Synthetic School"}},
          "enrollments":[{"id":"33333333-3333-4333-8333-333333333333","academicYear":{"id":"\(yearID)","name":"Synthetic 2026","startsOn":"2026-01-01T00:00:00Z","endsOn":"2026-12-31T00:00:00Z","isCurrent":true},"classroom":{"id":"44444444-4444-4444-8444-444444444444","name":"Synthetic 9A","gradeLevel":"9","teachingAssignments":[]}}],
          "subjects":[],
          "schedule":[{"id":"55555555-5555-4555-8555-555555555555","dayOfWeek":1,"startsAt":"08:00","endsAt":"09:00","room":"Private room","classroom":{"id":"44444444-4444-4444-8444-444444444444","name":"Synthetic 9A"},"teachingAssignment":{"id":"66666666-6666-4666-8666-666666666666","subject":{"id":"77777777-7777-4777-8777-777777777777","name":"Synthetic Mathematics"},"teacher":{"user":{"firstName":"Teacher","lastName":"Private"}}}}],
          "tasks":[{"id":"88888888-8888-4888-8888-888888888888","title":"Private task title","description":"Private task description","createdAt":"2026-12-01T00:00:00Z","dueAt":"2026-12-10T15:00:00Z","maxScore":"100","status":"PUBLISHED","studentStatus":"TURNED_IN","academicPeriod":{"id":"99999999-9999-4999-8999-999999999999","name":"Synthetic Period","isClosed":false},"teachingAssignment":{"id":"66666666-6666-4666-8666-666666666666","subject":{"id":"77777777-7777-4777-8777-777777777777","name":"Synthetic Mathematics","code":"MAT"},"classroom":{"id":"44444444-4444-4444-8444-444444444444","name":"Synthetic 9A"},"teacher":{"user":{"firstName":"Teacher","lastName":"Private"}}},"submission":null}],
          "events":[{"id":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa","title":"Private event title","description":"Private event description","startsAt":"2026-12-10T15:00:00Z","endsAt":"2026-12-10T16:00:00Z","location":"Private event location","audiences":[]}],
          "grades":[],
          "summary":[{"periodId":"99999999-9999-4999-8999-999999999999","period":"Synthetic Period","weightedAverage":"4.25"}]
        }
        """
    }
}
