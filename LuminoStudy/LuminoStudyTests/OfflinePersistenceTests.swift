import CryptoKit
import Foundation
import Security
import SwiftData
import Testing
@testable import LuminoStudy

@MainActor
struct OfflinePersistenceTests {
    @Test func attendanceSnapshotPersistsOnlyApprovedFieldsAndPreservesCivilDate() throws {
        let response = try JSONDecoder().decode(ApiStudentAttendanceResponseDto.self, from: Data(#"""
        {
          "enrollment":{"id":"11111111-1111-4111-8111-111111111111","academicYear":{"id":"22222222-2222-4222-8222-222222222222","name":"DO_NOT_PERSIST_YEAR"},"classroom":{"id":"33333333-3333-4333-8333-333333333333","name":"DO_NOT_PERSIST_CLASS","gradeLevel":"9"}},
          "academicYear":{"id":"22222222-2222-4222-8222-222222222222","name":"DO_NOT_PERSIST_YEAR"},
          "periods":[{"id":"44444444-4444-4444-8444-444444444444","name":"Synthetic Period","startsOn":"2026-01-01","endsOn":"2026-06-30","isClosed":false}],
          "items":[{"id":"55555555-5555-4555-8555-555555555555","attendanceDate":"2026-03-02T00:00:00Z","status":"ABSENT","note":"DO_NOT_PERSIST_NOTE","teachingAssignment":{"id":"66666666-6666-4666-8666-666666666666","subject":{"id":"77777777-7777-4777-8777-777777777777","name":"Synthetic Mathematics","code":"MAT-9"},"teacher":{"user":{"firstName":"DO_NOT_PERSIST_TEACHER","lastName":"Teacher"}}}}],
          "summary":{"total":1,"present":0,"absent":1,"late":0,"justified":0,"attendancePercentage":0}
        }
        """#.utf8))
        let periodID = "44444444-4444-4444-8444-444444444444"
        let filters = [
            "academicYearId": "22222222-2222-4222-8222-222222222222",
            "academicPeriodId": periodID
        ]

        let payload = try OfflineAttendanceCodec.encode(response, filters: filters)
        let encoded = String(decoding: payload, as: UTF8.self)
        let decoded = try OfflineAttendanceCodec.decode(
            payload,
            downloadedAt: Date(timeIntervalSince1970: 1_800_000_000),
            isFresh: false,
            academicPeriodId: periodID
        )

        #expect(!encoded.contains("DO_NOT_PERSIST"))
        #expect(decoded.isOfflineSnapshot)
        #expect(decoded.offlineSnapshotIsFresh == false)
        #expect(decoded.offlineSnapshotPeriodId == periodID)
        #expect(decoded.items.first?.attendanceDate == "2026-03-02")
        #expect(decoded.items.first?.subjectName == "Synthetic Mathematics")
        #expect(decoded.items.first?.note == nil)
        #expect(decoded.items.first?.teacherName.isEmpty == true)
        #expect(decoded.summary.absent == 1)
    }

    @Test func attendanceSnapshotRejectsUnapprovedFiltersAndNonCivilTimestamps() throws {
        let response = try JSONDecoder().decode(ApiStudentAttendanceResponseDto.self, from: Data(#"""
        {"enrollment":{"id":"11111111-1111-4111-8111-111111111111","academicYear":{"id":"22222222-2222-4222-8222-222222222222","name":"Synthetic Year"},"classroom":{"id":"33333333-3333-4333-8333-333333333333","name":"9A","gradeLevel":"9"}},"academicYear":{"id":"22222222-2222-4222-8222-222222222222","name":"Synthetic Year"},"periods":[{"id":"44444444-4444-4444-8444-444444444444","name":"P1","startsOn":"2026-01-01","endsOn":"2026-06-30","isClosed":false}],"items":[{"id":"55555555-5555-4555-8555-555555555555","attendanceDate":"2026-03-02T08:00:00Z","status":"ABSENT","note":null,"teachingAssignment":{"id":"66666666-6666-4666-8666-666666666666","subject":{"id":"77777777-7777-4777-8777-777777777777","name":"Mathematics","code":null},"teacher":{"user":{"firstName":"Synthetic","lastName":"Teacher"}}}}],"summary":{"total":1,"present":0,"absent":1,"late":0,"justified":0,"attendancePercentage":0}}
        """#.utf8))
        let filters = ["academicYearId": "22222222-2222-4222-8222-222222222222", "academicPeriodId": "44444444-4444-4444-8444-444444444444"]
        #expect(throws: OfflinePersistenceError.invalidSnapshot) {
            try OfflineAttendanceCodec.encode(response, filters: filters)
        }
    }

    @Test func attendanceRepositoryPersistsOnlyTheSelectedSignedPeriod() async throws {
        let fixture = try attendanceRepositoryFixture()
        let http = GradesOfflineTestHTTPClient(response: fixture.responseData)
        let cache = AttendanceOfflineTestCache(expectedFilters: fixture.filters, expectedHint: fixture.hint)
        let repository = makeAttendanceRepository(
            http: http,
            cache: cache,
            receiptSource: GradesOfflineTestReceiptSource(receipt: fixture.receipt)
        )

        let result = try await repository.loadAttendance(
            context: fixture.context,
            filters: StudentAttendanceFilters(academicPeriodId: fixture.periodID)
        )
        let request = try #require(await http.capturedRequests().first)
        let saved = await cache.savedSnapshot()

        #expect(request.path == "student-portal/attendance")
        #expect(request.queryItems.map(\.name) == ["academicYearId", "academicPeriodId"])
        #expect(request.queryItems.map(\.value) == [fixture.yearID, fixture.periodID])
        #expect(result.items.first?.note == "Synthetic note")
        #expect(saved?.filters == fixture.filters)
        #expect(saved?.grant.claims.modules.first?.module == OfflineAcademicModule.attendance.rawValue)
        #expect(saved?.response.items.first?.note == nil)
        #expect(saved?.response.items.first?.teacherName.isEmpty == true)
        #expect(saved?.response.items.first?.attendanceDate == "2026-12-02")
    }

    @Test func attendanceRepositoryUsesOnlyMatchingCacheForTemporaryFailureAndBlocks403() async throws {
        let fixture = try attendanceRepositoryFixture()
        let transientHTTP = GradesOfflineTestHTTPClient(error: HTTPClientError.http(statusCode: 503, error: nil))
        let transientCache = AttendanceOfflineTestCache(
            cached: fixture.cachedAttendance,
            expectedFilters: fixture.filters,
            expectedHint: fixture.hint
        )
        let transientRepository = makeAttendanceRepository(
            http: transientHTTP,
            cache: transientCache,
            receiptSource: NoOfflineGrantReceiptSource()
        )
        let cached = try await transientRepository.loadAttendance(
            context: fixture.context,
            filters: StudentAttendanceFilters(academicPeriodId: fixture.periodID)
        )
        #expect(cached.isOfflineSnapshot)
        #expect(cached.items.first?.note == nil)
        #expect(await transientCache.lastRead()?.filters == fixture.filters)

        let forbiddenHTTP = GradesOfflineTestHTTPClient(error: HTTPClientError.http(statusCode: 403, error: nil))
        let forbiddenCache = AttendanceOfflineTestCache(
            cached: fixture.cachedAttendance,
            expectedFilters: fixture.filters,
            expectedHint: fixture.hint
        )
        let forbiddenRepository = makeAttendanceRepository(
            http: forbiddenHTTP,
            cache: forbiddenCache,
            receiptSource: NoOfflineGrantReceiptSource()
        )
        do {
            _ = try await forbiddenRepository.loadAttendance(
                context: fixture.context,
                filters: StudentAttendanceFilters(academicPeriodId: fixture.periodID)
            )
            Issue.record("A 403 response must never fall back to stored Attendance")
        } catch let failure as StudentDashboardFailure {
            #expect(failure == .institutionAccessDenied)
        }
        #expect(await forbiddenCache.authorizationFailures() == [403])
        #expect(await forbiddenCache.readCount() == 0)
    }

    @Test func attendanceRepositoryNeverUsesSnapshotAfterRepeated401() async throws {
        let fixture = try attendanceRepositoryFixture()
        let http = ScriptedOfflineTestHTTPClient(failures: [
            .http(statusCode: 401, error: nil),
            .http(statusCode: 401, error: nil),
        ])
        let cache = AttendanceOfflineTestCache(
            cached: fixture.cachedAttendance,
            expectedFilters: fixture.filters,
            expectedHint: fixture.hint
        )
        let repository = makeAttendanceRepository(http: http, cache: cache, receiptSource: NoOfflineGrantReceiptSource())

        do {
            _ = try await repository.loadAttendance(
                context: fixture.context,
                filters: StudentAttendanceFilters(academicPeriodId: fixture.periodID)
            )
            Issue.record("A repeated 401 must block Attendance cache fallback")
        } catch let failure as StudentDashboardFailure {
            #expect(failure == .unauthorized)
        }
        #expect(await http.capturedRequests().count == 2)
        #expect(await cache.authorizationFailures() == [401])
        #expect(await cache.readCount() == 0)
    }

    @Test func initial401AndTransientTokenRefreshNeverReadGradesCache() async throws {
        let fixture = try gradesRepositoryFixture()
        let http = ScriptedOfflineTestHTTPClient(failures: [
            .http(statusCode: 401, error: nil)
        ])
        let cache = GradesOfflineTestCache(
            cached: fixture.cachedGrades,
            expectedFilters: [
                "academicYearId": fixture.yearID,
                "academicPeriodId": fixture.periodID
            ],
            expectedHint: fixture.hint
        )
        let authentication = TransientRefreshTestAuthentication()
        let challengeHandler = OfflineAuthenticationChallengeSpy()
        let repository = try makeGradesRepository(
            http: http,
            cache: cache,
            receiptSource: NoOfflineGrantReceiptSource(),
            authentication: authentication,
            authenticationChallengeHandler: { await challengeHandler.record() }
        )

        do {
            _ = try await repository.loadGrades(context: fixture.context, academicPeriodId: fixture.periodID)
            Issue.record("A transient refresh failure after 401 must not return cached Grades")
        } catch let failure as StudentDashboardFailure {
            #expect(failure == .networkUnavailable)
        }

        #expect(await challengeHandler.count() == 1)
        #expect(await authentication.refreshCalls == 1)
        #expect(await cache.readCount() == 0)
        #expect(await http.capturedRequests().count == 1)
    }

    @Test func attendanceScopeSelectionFailsClosedForAmbiguousPeriods() throws {
        let fixture = try attendanceRepositoryFixture()
        let otherPeriodScope = try OfflineSnapshotScope(
            userID: fixture.scope.userID,
            sessionID: fixture.scope.sessionID,
            deviceThumbprint: fixture.scope.deviceThumbprint,
            institutionID: fixture.scope.institutionID,
            role: fixture.scope.role,
            studentID: fixture.scope.studentID,
            contextRevision: fixture.scope.contextRevision,
            module: .attendance,
            filters: [
                "academicYearId": fixture.yearID,
                "academicPeriodId": "cccccccc-cccc-4ccc-8ccc-cccccccccccc"
            ]
        )

        #expect(OfflineGrantScopeSelection.uniqueFilters(
            from: [fixture.scope],
            module: .attendance,
            requestedFilters: [:],
            matching: fixture.hint
        ) == fixture.scope.filters)
        #expect(OfflineGrantScopeSelection.uniqueFilters(
            from: [fixture.scope, otherPeriodScope],
            module: .attendance,
            requestedFilters: [:],
            matching: fixture.hint
        ) == nil)
        #expect(OfflineGrantScopeSelection.uniqueFilters(
            from: [fixture.scope, otherPeriodScope],
            module: .attendance,
            requestedFilters: ["academicPeriodId": fixture.periodID],
            matching: fixture.hint
        ) == fixture.scope.filters)
    }

    @Test func attendanceRepositoryWillNotUsePeriodCacheForAdditionalFilters() async throws {
        let fixture = try attendanceRepositoryFixture()
        let http = GradesOfflineTestHTTPClient(error: HTTPClientError.http(statusCode: 503, error: nil))
        let cache = AttendanceOfflineTestCache(
            cached: fixture.cachedAttendance,
            expectedFilters: fixture.filters,
            expectedHint: fixture.hint
        )
        let repository = makeAttendanceRepository(http: http, cache: cache, receiptSource: NoOfflineGrantReceiptSource())

        do {
            _ = try await repository.loadAttendance(
                context: fixture.context,
                filters: StudentAttendanceFilters(academicPeriodId: fixture.periodID, status: "ABSENT")
            )
            Issue.record("A request with a status filter is not covered by the signed year-period grant")
        } catch let failure as StudentDashboardFailure {
            #expect(failure == .server)
        }
        #expect(await cache.readCount() == 0)
    }

    @Test func attendanceGrantSelectionRequiresOneExactSignedPeriodPartition() throws {
        let yearID = "33333333-3333-4333-8333-333333333333"
        let periodID = "44444444-4444-4444-8444-444444444444"
        let hint = PortalContext(
            profileID: "11111111-1111-4111-8111-111111111111",
            schoolID: "22222222-2222-4222-8222-222222222222",
            role: .student
        )
        func scope(year: String, period: String) throws -> OfflineSnapshotScope {
            try OfflineSnapshotScope(
                userID: hint.profileID,
                sessionID: "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa",
                deviceThumbprint: String(repeating: "A", count: 43),
                institutionID: hint.schoolID,
                role: hint.role.rawValue,
                studentID: "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb",
                contextRevision: String(repeating: "B", count: 43),
                module: .attendance,
                filters: ["academicYearId": year, "academicPeriodId": period]
            )
        }
        let first = try scope(year: yearID, period: periodID)
        let second = try scope(year: yearID, period: "cccccccc-cccc-4ccc-8ccc-cccccccccccc")

        #expect(OfflineGrantScopeSelection.uniqueFilters(
            from: [first],
            module: .attendance,
            requestedFilters: ["academicPeriodId": periodID],
            matching: hint
        ) == first.filters)
        #expect(OfflineGrantScopeSelection.uniqueFilters(
            from: [first, second],
            module: .attendance,
            requestedFilters: [:],
            matching: hint
        ) == nil)
        #expect(OfflineGrantScopeSelection.uniqueFilters(
            from: [first, second],
            module: .attendance,
            requestedFilters: ["academicPeriodId": "dddddddd-dddd-4ddd-8ddd-dddddddddddd"],
            matching: hint
        ) == nil)
    }

    @Test func gradesSnapshotPersistsOnlyTheApprovedAllowlist() throws {
        let response = try JSONDecoder().decode(ApiStudentGradesResponseDto.self, from: Data(#"""
        {
          "periods":[{"id":"11111111-1111-4111-8111-111111111111","name":"Synthetic Period","startsOn":"2026-01-01","endsOn":"2026-06-30","isClosed":false}],
          "items":[{
            "id":"22222222-2222-4222-8222-222222222222","score":"4.50","comment":"DO_NOT_PERSIST_COMMENT",
            "enrollment":{"id":"33333333-3333-4333-8333-333333333333","academicYear":{"id":"44444444-4444-4444-8444-444444444444","name":"DO_NOT_PERSIST_YEAR"},"classroom":{"id":"55555555-5555-4555-8555-555555555555","name":"DO_NOT_PERSIST_CLASS"}},
            "assessment":{"id":"66666666-6666-4666-8666-666666666666","name":"DO_NOT_PERSIST_ASSESSMENT","createdAt":"2026-02-03T12:00:00Z","weight":"20.00","maxScore":"5.00","academicPeriod":{"id":"11111111-1111-4111-8111-111111111111","name":"Synthetic Period"},
              "teachingAssignment":{"id":"77777777-7777-4777-8777-777777777777","subject":{"id":"88888888-8888-4888-8888-888888888888","name":"Synthetic Mathematics","code":"MAT-9"},"classroom":{"id":"55555555-5555-4555-8555-555555555555","name":"DO_NOT_PERSIST_CLASS"},"teacher":{"user":{"firstName":"DO_NOT_PERSIST_TEACHER","lastName":"Teacher"}}}}
          }],
          "summary":[{"periodId":"11111111-1111-4111-8111-111111111111","period":"Synthetic Period","weightedAverage":"4.50"}]
        }
        """#.utf8))

        let payload = try OfflineGradesCodec.encode(response)
        let encoded = String(decoding: payload, as: UTF8.self)
        let decoded = try OfflineGradesCodec.decode(
            payload,
            downloadedAt: Date(timeIntervalSince1970: 1_800_000_000),
            isFresh: true
        )

        #expect(!encoded.contains("DO_NOT_PERSIST"))
        #expect(decoded.isOfflineSnapshot)
        #expect(decoded.offlineSnapshotUpdatedAt == Date(timeIntervalSince1970: 1_800_000_000))
        #expect(decoded.periods.first?.name == "Synthetic Period")
        #expect(decoded.items.first?.score == "4.50")
        #expect(decoded.items.first?.weight == "20.00")
        #expect(decoded.items.first?.subjectCode == "MAT-9")
        #expect(decoded.items.first?.assessmentName.isEmpty == true)
        #expect(decoded.items.first?.comment == nil)
        #expect(decoded.items.first?.classroomName.isEmpty == true)
        #expect(decoded.items.first?.teacherName.isEmpty == true)
        #expect(decoded.items.first?.createdAt.isEmpty == true)
        #expect(decoded.summaries.first?.weightedAverage == "4.50")
    }

    @Test func gradesSnapshotRejectsDecimalPrecisionOutsideBackendColumns() throws {
        let response = try JSONDecoder().decode(ApiStudentGradesResponseDto.self, from: Data(#"""
        {"periods":[{"id":"11111111-1111-4111-8111-111111111111","name":"P1","startsOn":"2026-01-01","endsOn":"2026-06-30","isClosed":false}],
         "items":[{"id":"22222222-2222-4222-8222-222222222222","score":"1234567.00","comment":null,
          "enrollment":{"id":"33333333-3333-4333-8333-333333333333","academicYear":{"id":"44444444-4444-4444-8444-444444444444","name":"2026"},"classroom":{"id":"55555555-5555-4555-8555-555555555555","name":"9A"}},
          "assessment":{"id":"66666666-6666-4666-8666-666666666666","name":"Quiz","createdAt":"2026-02-03T12:00:00Z","weight":"20.00","maxScore":"5.00","academicPeriod":{"id":"11111111-1111-4111-8111-111111111111","name":"P1"},"teachingAssignment":{"id":"77777777-7777-4777-8777-777777777777","subject":{"id":"88888888-8888-4888-8888-888888888888","name":"Mathematics","code":"MAT"},"classroom":{"id":"55555555-5555-4555-8555-555555555555","name":"9A"},"teacher":{"user":{"firstName":"Synthetic","lastName":"Teacher"}}}}}],"summary":[]}
        """#.utf8))

        #expect(throws: OfflinePersistenceError.invalidSnapshot) {
            try OfflineGradesCodec.encode(response)
        }
    }

    @Test func gradesGrantScopeBindsAcademicYearAndPeriodExactly() async throws {
        let clock = MutableOfflineTestClock()
        let vault = InMemoryOfflineKeyVault()
        let publicKey = try await vault.devicePublicJWK()
        let scope = try OfflineSnapshotScope(
            userID: "11111111-1111-4111-8111-111111111111",
            sessionID: "22222222-2222-4222-8222-222222222222",
            deviceThumbprint: OfflineGrantVerifier.thumbprint(for: publicKey),
            institutionID: "33333333-3333-4333-8333-333333333333",
            role: "STUDENT",
            studentID: "44444444-4444-4444-8444-444444444444",
            contextRevision: String(repeating: "A", count: 43),
            module: .grades,
            filters: [
                "academicYearId": "55555555-5555-4555-8555-555555555555",
                "academicPeriodId": "66666666-6666-4666-8666-666666666666"
            ]
        )
        let signing = OfflineTestGrantSigner()
        let receipt = try signing.receipt(scope: scope, clock: clock)
        try OfflineGrantVerifier(clock: clock).verifyForOfflineUse(receipt, expectedScope: scope)

        let differentYear = try OfflineSnapshotScope(
            userID: scope.userID,
            sessionID: scope.sessionID,
            deviceThumbprint: scope.deviceThumbprint,
            institutionID: scope.institutionID,
            role: scope.role,
            studentID: scope.studentID,
            contextRevision: scope.contextRevision,
            module: .grades,
            filters: [
                "academicYearId": "77777777-7777-4777-8777-777777777777",
                "academicPeriodId": "66666666-6666-4666-8666-666666666666"
            ]
        )
        #expect(throws: OfflinePersistenceError.contextMismatch) {
            try OfflineGrantVerifier(clock: clock).verifyForOfflineUse(receipt, expectedScope: differentYear)
        }
    }

    @Test func gradesRepositorySavesOnlineResponseToExactSignedYearPeriodScope() async throws {
        let fixture = try gradesRepositoryFixture()
        let http = GradesOfflineTestHTTPClient(response: fixture.responseData)
        let cache = GradesOfflineTestCache()
        let receiptSource = GradesOfflineTestReceiptSource(receipt: fixture.receipt)
        let repository = try makeGradesRepository(http: http, cache: cache, receiptSource: receiptSource)

        let grades = try await repository.loadGrades(context: fixture.context, academicPeriodId: fixture.periodID)
        let captured = await http.capturedRequests()
        let saved = await cache.savedSnapshot()

        #expect(grades.items.first?.subjectName == "Synthetic Mathematics")
        #expect(captured.first?.path == "student-portal/grades")
        #expect(captured.first?.queryItems.map(\.name) == ["academicYearId", "academicPeriodId"])
        #expect(captured.first?.queryItems.map(\.value) == [fixture.yearID, fixture.periodID])
        #expect(saved?.filters == ["academicYearId": fixture.yearID, "academicPeriodId": fixture.periodID])
        #expect(saved?.grant.claims.modules.first?.module == OfflineAcademicModule.grades.rawValue)
        #expect(saved?.hint == fixture.hint)
        #expect(saved?.response.items.first?.comment == nil)
        #expect(saved?.response.items.first?.assessmentName.isEmpty == true)
        #expect(saved?.response.items.first?.teacherName.isEmpty == true)
    }

    @Test func gradesRepositoryUsesExactPeriodSnapshotAfterTransientServerFailure() async throws {
        let fixture = try gradesRepositoryFixture()
        let http = GradesOfflineTestHTTPClient(error: HTTPClientError.http(statusCode: 503, error: nil))
        let cache = GradesOfflineTestCache(
            cached: fixture.cachedGrades,
            expectedFilters: ["academicYearId": fixture.yearID, "academicPeriodId": fixture.periodID],
            expectedHint: fixture.hint
        )
        let repository = try makeGradesRepository(http: http, cache: cache, receiptSource: NoOfflineGrantReceiptSource())

        let grades = try await repository.loadGrades(context: fixture.context, academicPeriodId: fixture.periodID)
        let read = await cache.lastRead()

        #expect(grades.isOfflineSnapshot)
        #expect(grades.items.first?.subjectName == "Synthetic Mathematics")
        #expect(grades.items.first?.comment == nil)
        #expect(grades.items.first?.assessmentName.isEmpty == true)
        #expect(read?.filters == ["academicYearId": fixture.yearID, "academicPeriodId": fixture.periodID])
        #expect(read?.hint == fixture.hint)
    }

    @Test func gradesRepositoryReadsAuthorizedSnapshotWithoutNetworkDuringOfflineSession() async throws {
        let fixture = try gradesRepositoryFixture()
        let http = GradesOfflineTestHTTPClient(error: HTTPClientError.networkUnavailable)
        let cache = GradesOfflineTestCache(
            cached: fixture.cachedGrades,
            expectedFilters: ["academicYearId": fixture.yearID, "academicPeriodId": fixture.periodID],
            expectedHint: fixture.hint,
            offlineSession: true
        )
        let repository = try makeGradesRepository(http: http, cache: cache, receiptSource: NoOfflineGrantReceiptSource())

        let grades = try await repository.loadGrades(context: fixture.context, academicPeriodId: fixture.periodID)

        #expect(grades.isOfflineSnapshot)
        #expect(grades.offlineSnapshotIsFresh == false)
        #expect(grades.items.first?.comment == nil)
        #expect(await http.capturedRequests().isEmpty)
        #expect(await cache.readCount() == 1)
    }

    @Test func gradesRepositoryDoesNotFallbackAcrossPeriodsOrAfterForbiddenResponse() async throws {
        let fixture = try gradesRepositoryFixture()
        let http = GradesOfflineTestHTTPClient(error: HTTPClientError.http(statusCode: 503, error: nil))
        let cache = GradesOfflineTestCache(
            cached: fixture.cachedGrades,
            expectedFilters: ["academicYearId": fixture.yearID, "academicPeriodId": fixture.periodID],
            expectedHint: fixture.hint
        )
        let repository = try makeGradesRepository(http: http, cache: cache, receiptSource: NoOfflineGrantReceiptSource())

        do {
            _ = try await repository.loadGrades(context: fixture.context, academicPeriodId: "99999999-9999-4999-8999-999999999999")
            Issue.record("A cache entry from a different period must not be returned")
        } catch let failure as StudentDashboardFailure {
            #expect(failure == .server)
        }
        #expect(await cache.readCount() == 1)

        let forbiddenHTTP = GradesOfflineTestHTTPClient(error: HTTPClientError.http(statusCode: 403, error: nil))
        let forbiddenCache = GradesOfflineTestCache(
            cached: fixture.cachedGrades,
            expectedFilters: ["academicYearId": fixture.yearID, "academicPeriodId": fixture.periodID],
            expectedHint: fixture.hint
        )
        let forbiddenRepository = try makeGradesRepository(
            http: forbiddenHTTP,
            cache: forbiddenCache,
            receiptSource: NoOfflineGrantReceiptSource()
        )
        do {
            _ = try await forbiddenRepository.loadGrades(context: fixture.context, academicPeriodId: fixture.periodID)
            Issue.record("A 403 response must remain an authorization failure")
        } catch let failure as StudentDashboardFailure {
            #expect(failure == .institutionAccessDenied)
        }
        #expect(await forbiddenCache.readCount() == 0)
        #expect(await forbiddenCache.authorizationFailures() == [403])
    }

    @Test func gradesOfflineScopeSelectionUsesOnlyOneExactSignedYearPeriodPartition() throws {
        let fixture = try gradesRepositoryFixture()
        let otherPeriodScope = try OfflineSnapshotScope(
            userID: fixture.scope.userID,
            sessionID: fixture.scope.sessionID,
            deviceThumbprint: fixture.scope.deviceThumbprint,
            institutionID: fixture.scope.institutionID,
            role: fixture.scope.role,
            studentID: fixture.scope.studentID,
            contextRevision: fixture.scope.contextRevision,
            module: .grades,
            filters: [
                "academicYearId": fixture.yearID,
                "academicPeriodId": "cccccccc-cccc-4ccc-8ccc-cccccccccccc"
            ]
        )

        #expect(OfflineGrantScopeSelection.uniqueFilters(
            from: [fixture.scope],
            module: .grades,
            requestedFilters: [:],
            matching: fixture.hint
        ) == fixture.scope.filters)
        #expect(OfflineGrantScopeSelection.uniqueFilters(
            from: [fixture.scope, otherPeriodScope],
            module: .grades,
            requestedFilters: [:],
            matching: fixture.hint
        ) == nil)
        #expect(OfflineGrantScopeSelection.uniqueFilters(
            from: [fixture.scope, otherPeriodScope],
            module: .grades,
            requestedFilters: ["academicPeriodId": fixture.periodID],
            matching: fixture.hint
        ) == fixture.scope.filters)
    }

    @Test(arguments: ["monitor", "leaf", "unknown-icon", nil] as [String?],
          ["yellow", "indigo", "green", "unknown-color", nil] as [String?])
    func subjectsSnapshotContainsOnlyTheApprovedAllowlist(iconKey: String?, colorKey: String?) throws {
        let response = ApiStudentSubjectResponseDto(
            id: "11111111-1111-4111-8111-111111111111",
            name: "Matemáticas",
            code: "MAT-9",
            assignmentId: "22222222-2222-4222-8222-222222222222",
            classroom: ApiStudentSubjectClassroomDto(
                id: "33333333-3333-4333-8333-333333333333",
                name: "9A",
                gradeLevel: "9"
            ),
            classroomId: "33333333-3333-4333-8333-333333333333",
            teacher: ApiStudentTeacherUserDto(firstName: "Do not store", lastName: "Teacher"),
            academicYear: ApiStudentSubjectAcademicYearDto(
                id: "44444444-4444-4444-8444-444444444444",
                name: "2026"
            ),
            iconKey: iconKey, colorKey: colorKey
        )

        let payload = try OfflineSubjectsScheduleCodec.encodeSubjects([response])
        let encodedText = String(decoding: payload, as: UTF8.self)
        let decoded = try OfflineSubjectsScheduleCodec.decodeSubjects(payload)

        #expect(!encodedText.contains("Do not store"))
        #expect(!encodedText.contains("Teacher"))
        #expect(decoded.count == 1)
        #expect(decoded[0].name == "Matemáticas")
        #expect(decoded[0].teacherFirstName.isEmpty)
        #expect(decoded[0].teacherLastName.isEmpty)
        #expect(decoded[0].iconKey == (iconKey == "unknown-icon" ? nil : iconKey))
        #expect(decoded[0].colorKey == (colorKey == "unknown-color" ? nil : colorKey))
        #expect(!encodedText.contains("unknown-"))
    }

    @Test func subjectSnapshotRejectsTextBeyondApprovedColumnLimits() {
        let response = ApiStudentSubjectResponseDto(
            id: "11111111-1111-4111-8111-111111111111",
            name: String(repeating: "A", count: 121),
            code: nil,
            assignmentId: "22222222-2222-4222-8222-222222222222",
            classroom: ApiStudentSubjectClassroomDto(
                id: "33333333-3333-4333-8333-333333333333",
                name: "9A",
                gradeLevel: nil
            ),
            classroomId: "33333333-3333-4333-8333-333333333333",
            teacher: ApiStudentTeacherUserDto(firstName: "Synthetic", lastName: "Teacher"),
            academicYear: ApiStudentSubjectAcademicYearDto(
                id: "44444444-4444-4444-8444-444444444444",
                name: "2026"
            )
        )

        #expect(throws: OfflinePersistenceError.invalidSnapshot) {
            try OfflineSubjectsScheduleCodec.encodeSubjects([response])
        }
    }

    @Test func scheduleWireTimeMapsOnlyTheConfirmedCivilAnchor() throws {
        #expect(try OfflineSubjectsScheduleCodec.parseWireCivilTime("1970-01-01T08:00:00.000Z") == "08:00:00")
        #expect(throws: OfflinePersistenceError.invalidSnapshot) {
            try OfflineSubjectsScheduleCodec.parseWireCivilTime("1970-01-01T09:00:00Z")
        }
        #expect(throws: OfflinePersistenceError.invalidSnapshot) {
            try OfflineSubjectsScheduleCodec.parseWireCivilTime("1970-01-01T09:00:00.001Z")
        }
        #expect(throws: OfflinePersistenceError.invalidSnapshot) {
            try OfflineSubjectsScheduleCodec.parseWireCivilTime("1970-01-01T08:00:00-05:00")
        }
        #expect(throws: OfflinePersistenceError.invalidSnapshot) {
            try OfflineSubjectsScheduleCodec.parseWireCivilTime("1970-01-02T08:00:00.000Z")
        }
        #expect(throws: OfflinePersistenceError.invalidSnapshot) {
            try OfflineSubjectsScheduleCodec.parseWireCivilTime("1970-01-01T28:00:00.000Z")
        }
    }

    @Test(arguments: ["monitor", "leaf", "unknown-icon", nil] as [String?],
          ["yellow", "indigo", "green", "unknown-color", nil] as [String?])
    func scheduleSnapshotExcludesClassroomRoomAndTeacherFields(iconKey: String?, colorKey: String?) throws {
        let iconJSON = iconKey.map { "\"\($0)\"" } ?? "null"
        let colorJSON = colorKey.map { "\"\($0)\"" } ?? "null"
        let response = try JSONDecoder().decode([ApiStudentScheduleDto].self, from: Data("""
        [{
          "id":"11111111-1111-4111-8111-111111111111",
          "dayOfWeek":1,
          "startsAt":"1970-01-01T08:00:00.000Z",
          "endsAt":"1970-01-01T09:00:00.000Z",
          "room":"Do not persist room",
          "classroom":{"id":"22222222-2222-4222-8222-222222222222","name":"9A"},
          "teachingAssignment":{
            "id":"33333333-3333-4333-8333-333333333333",
            "subject":{"id":"44444444-4444-4444-8444-444444444444","name":"Matemáticas","iconKey":\(iconJSON),"colorKey":\(colorJSON)},
            "teacher":{"user":{"firstName":"Do not persist","lastName":"Teacher"}}
          }
        }]
        """.utf8))
        let payload = try OfflineSubjectsScheduleCodec.encodeSchedule(response)
        let encodedText = String(decoding: payload, as: UTF8.self)
        let decoded = try OfflineSubjectsScheduleCodec.decodeSchedule(payload)

        #expect(!encodedText.contains("Do not persist"))
        #expect(!encodedText.contains("Teacher"))
        #expect(!encodedText.contains("Do not persist room"))
        #expect(decoded.first?.startsAt == "08:00:00")
        #expect(decoded.first?.endsAt == "09:00:00")
        #expect(decoded.first?.teacherFirstName.isEmpty == true)
        #expect(decoded.first?.classroomName.isEmpty == true)
        #expect(decoded.first?.iconKey == (iconKey == "unknown-icon" ? nil : iconKey))
        #expect(decoded.first?.colorKey == (colorKey == "unknown-color" ? nil : colorKey))
        #expect(!encodedText.contains("unknown-"))
    }

    @Test func contextPreferenceRequiresExactlyOneHint() throws {
        let suite = "offline-context-hint-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = UserDefaultsPortalContextPreferenceStore(defaults: defaults)
        let first = PortalContext(
            profileID: "11111111-1111-4111-8111-111111111111",
            schoolID: "22222222-2222-4222-8222-222222222222",
            role: .student
        )
        preferences.save(first)
        #expect(preferences.uniqueSavedContextHint() == first)

        let second = PortalContext(
            profileID: "33333333-3333-4333-8333-333333333333",
            schoolID: "44444444-4444-4444-8444-444444444444",
            role: .student
        )
        preferences.save(second)
        #expect(preferences.uniqueSavedContextHint() == nil)
    }

    @Test func offlineGrantDiscoveryAggregatesModuleGrantsForOneSignedContextAndRejectsAmbiguity() async throws {
        let clock = MutableOfflineTestClock()
        let vault = InMemoryOfflineKeyVault()
        let subjectsScope = try await makeUnfilteredScope(vault: vault, module: .subjects)
        let scheduleScope = try await makeUnfilteredScope(vault: vault, module: .schedule)
        let signer = OfflineTestGrantSigner()
        let container = try makeContainer()
        let store = EncryptedOfflineSnapshotStore(container: container, keyVault: vault, clock: clock)
        await authorizeStoreAccess(store)

        let subjectsGrant = try signer.receipt(scope: subjectsScope, clock: clock)
        try await store.save(
            OfflineSnapshotDraft(scope: subjectsScope, allowlistedPayload: Data("subjects".utf8)),
            grant: subjectsGrant
        )
        let hint = PortalContext(profileID: subjectsScope.userID, schoolID: subjectsScope.institutionID, role: .student)
        let access = try await store.discoverOfflineAccess(matching: hint)
        #expect(access?.context.userID == subjectsScope.userID)
        #expect(access?.scopes == [subjectsScope])

        let differentInstitution = PortalContext(
            profileID: hint.profileID,
            schoolID: UUID().uuidString.lowercased(),
            role: .student
        )
        #expect(try await store.discoverOfflineAccess(matching: differentInstitution) == nil)

        clock.advance(by: 60 * 60)
        let scheduleGrant = try signer.receipt(scope: scheduleScope, clock: clock)
        try await store.save(
            OfflineSnapshotDraft(scope: scheduleScope, allowlistedPayload: Data("schedule".utf8)),
            grant: scheduleGrant
        )
        let combined = try #require(try await store.discoverOfflineAccess(matching: hint))
        #expect(Set(combined.scopes) == Set([subjectsScope, scheduleScope]))
        #expect(combined.authorizationValidFor <= 7 * 60 * 60)
        #expect(combined.authorizationValidFor > 7 * 60 * 60 - 1)

        let otherSessionScope = try OfflineSnapshotScope(
            userID: subjectsScope.userID,
            sessionID: UUID().uuidString.lowercased(),
            deviceThumbprint: subjectsScope.deviceThumbprint,
            institutionID: subjectsScope.institutionID,
            role: subjectsScope.role,
            studentID: subjectsScope.studentID,
            contextRevision: subjectsScope.contextRevision,
            module: .dashboard
        )
        try await store.save(
            OfflineSnapshotDraft(scope: otherSessionScope, allowlistedPayload: Data("other-session".utf8)),
            grant: try signer.receipt(scope: otherSessionScope, clock: clock)
        )
        await #expect(throws: OfflinePersistenceError.contextMismatch) {
            try await store.discoverOfflineAccess(matching: hint)
        }
    }

    @Test func offlineGrantDiscoveryRejectsMixedAuthorizationVersions() async throws {
        let clock = MutableOfflineTestClock()
        let vault = InMemoryOfflineKeyVault()
        let subjectsScope = try await makeUnfilteredScope(vault: vault, module: .subjects)
        let dashboardScope = try await makeUnfilteredScope(vault: vault, module: .dashboard)
        let signer = OfflineTestGrantSigner()
        let store = EncryptedOfflineSnapshotStore(container: try makeContainer(), keyVault: vault, clock: clock)
        await authorizeStoreAccess(store)
        try await store.save(
            OfflineSnapshotDraft(scope: subjectsScope, allowlistedPayload: Data("subjects-v1".utf8)),
            grant: try signer.receipt(scope: subjectsScope, clock: clock, authVersion: 1)
        )
        try await store.save(
            OfflineSnapshotDraft(scope: dashboardScope, allowlistedPayload: Data("dashboard-v2".utf8)),
            grant: try signer.receipt(scope: dashboardScope, clock: clock, authVersion: 2)
        )

        let hint = PortalContext(
            profileID: subjectsScope.userID,
            schoolID: subjectsScope.institutionID,
            role: .student
        )
        await #expect(throws: OfflinePersistenceError.contextMismatch) {
            try await store.discoverOfflineAccess(matching: hint)
        }
    }

    @Test func connectivityLossDiscoversFirstFetchGrantForActiveContext() async throws {
        let clock = MutableOfflineTestClock()
        let vault = InMemoryOfflineKeyVault()
        let scope = try await makeUnfilteredScope(vault: vault, module: .subjects)
        let signer = OfflineTestGrantSigner()
        let store = EncryptedOfflineSnapshotStore(container: try makeContainer(), keyVault: vault, clock: clock)
        await authorizeStoreAccess(store)
        let grant = try signer.receipt(scope: scope, clock: clock)
        try await store.save(
            OfflineSnapshotDraft(scope: scope, allowlistedPayload: Data("first-online-fetch".utf8)),
            grant: grant
        )

        let hint = PortalContext(profileID: scope.userID, schoolID: scope.institutionID, role: .student)
        let context = OfflineAuthorizedContext(
            scope: scope,
            grantID: grant.claims.jti,
            backendValidatedAt: Date(timeIntervalSince1970: TimeInterval(grant.backendValidatedAt))
        )
        let discovered = try await OfflinePersistenceRuntime.verifiedAccessForConnectivityLoss(
            matching: hint,
            existingContext: context,
            authorizedScopes: [scope],
            using: store
        )

        #expect(discovered?.context.userID == scope.userID)
        #expect(discovered?.scopes == [scope])
        #expect(try await store.read(scope: scope)?.payload == Data("first-online-fetch".utf8))
    }

    @Test func connectivityLossCannotUsePersistedGrantWithoutCurrentProcessAuthorization() async throws {
        let clock = MutableOfflineTestClock()
        let vault = InMemoryOfflineKeyVault()
        let store = EncryptedOfflineSnapshotStore(container: try makeContainer(), keyVault: vault, clock: clock)
        await authorizeStoreAccess(store)
        let scope = try await makeUnfilteredScope(vault: vault, module: .subjects)
        try await store.save(
            OfflineSnapshotDraft(scope: scope, allowlistedPayload: Data("previous-process".utf8)),
            grant: OfflineTestGrantSigner().receipt(scope: scope, clock: clock)
        )
        let hint = PortalContext(
            profileID: scope.userID,
            schoolID: scope.institutionID,
            role: .student
        )

        let persisted = try #require(try await store.discoverOfflineAccess(matching: hint))
        let access = try await OfflinePersistenceRuntime.verifiedAccessForConnectivityLoss(
            matching: hint,
            existingContext: nil,
            authorizedScopes: [],
            using: store
        )

        #expect(persisted.scopes == [scope])
        #expect(access == nil)
    }

    @Test func foregroundAuthorizationRejectsStaleGenerationOrContext() async throws {
        let vault = InMemoryOfflineKeyVault()
        let scope = try await makeUnfilteredScope(vault: vault, module: .subjects)
        let context = OfflineAuthorizedContext(
            scope: scope,
            grantID: "66666666-6666-4666-8666-666666666666",
            backendValidatedAt: Date(timeIntervalSince1970: 1_800_000_000)
        )
        let portal = PortalContext(profileID: scope.userID, schoolID: scope.institutionID, role: .student)
        let leaseID = UUID()

        #expect(OfflinePersistenceRuntime.foregroundAuthorizationIsCurrent(
            expectedGeneration: 7,
            currentGeneration: 7,
            expectedPortalContext: portal,
            currentPortalContext: portal,
            expectedOfflineContext: context,
            currentOfflineContext: context,
            expectedLeaseID: leaseID,
            currentLeaseID: leaseID
        ))
        #expect(!OfflinePersistenceRuntime.foregroundAuthorizationIsCurrent(
            expectedGeneration: 7,
            currentGeneration: 8,
            expectedPortalContext: portal,
            currentPortalContext: portal,
            expectedOfflineContext: context,
            currentOfflineContext: context,
            expectedLeaseID: leaseID,
            currentLeaseID: leaseID
        ))
        #expect(!OfflinePersistenceRuntime.foregroundAuthorizationIsCurrent(
            expectedGeneration: 7,
            currentGeneration: 7,
            expectedPortalContext: portal,
            currentPortalContext: PortalContext(
                profileID: scope.userID,
                schoolID: "77777777-7777-4777-8777-777777777777",
                role: .student
            ),
            expectedOfflineContext: context,
            currentOfflineContext: context,
            expectedLeaseID: leaseID,
            currentLeaseID: leaseID
        ))
        #expect(!OfflinePersistenceRuntime.foregroundAuthorizationIsCurrent(
            expectedGeneration: 7,
            currentGeneration: 7,
            expectedPortalContext: portal,
            currentPortalContext: portal,
            expectedOfflineContext: context,
            currentOfflineContext: context,
            expectedLeaseID: leaseID,
            currentLeaseID: UUID()
        ))
    }

    @Test func forbiddenResponseInvalidatesOnlyAffectedOfflinePartition() async throws {
        let clock = MutableOfflineTestClock()
        let vault = InMemoryOfflineKeyVault()
        let subjects = try await makeUnfilteredScope(vault: vault, module: .subjects)
        let schedule = try await makeUnfilteredScope(vault: vault, module: .schedule)
        let signer = OfflineTestGrantSigner()
        let store = EncryptedOfflineSnapshotStore(container: try makeContainer(), keyVault: vault, clock: clock)
        await authorizeStoreAccess(store)
        for scope in [subjects, schedule] {
            try await store.save(
                OfflineSnapshotDraft(scope: scope, allowlistedPayload: Data(scope.module.rawValue.utf8)),
                grant: signer.receipt(scope: scope, clock: clock)
            )
        }

        try await store.authorizationRejected(statusCode: 403, scope: subjects)

        let hint = PortalContext(profileID: subjects.userID, schoolID: subjects.institutionID, role: .student)
        let remaining = try await store.discoverOfflineAccess(matching: hint)
        #expect(remaining?.scopes == [schedule])
        #expect(try await store.read(scope: subjects) == nil)
        #expect(try await store.read(scope: schedule)?.payload == Data("schedule".utf8))
    }

    @Test func rejectedUnauthorizedSnapshotCannotBeRediscovered() async throws {
        let clock = MutableOfflineTestClock()
        let vault = InMemoryOfflineKeyVault()
        let scope = try await makeUnfilteredScope(vault: vault, module: .subjects)
        let signer = OfflineTestGrantSigner()
        let container = try makeContainer()
        let store = EncryptedOfflineSnapshotStore(container: container, keyVault: vault, clock: clock)
        await authorizeStoreAccess(store)
        try await store.save(
            OfflineSnapshotDraft(scope: scope, allowlistedPayload: Data("subjects".utf8)),
            grant: signer.receipt(scope: scope, clock: clock)
        )
        try await store.authorizationRejected(statusCode: 401, scope: scope)
        let hint = PortalContext(profileID: scope.userID, schoolID: scope.institutionID, role: .student)

        await #expect(throws: OfflinePersistenceError.authorizationRevalidationRequired) {
            try await store.discoverOfflineAccess(matching: hint)
        }
    }

    @Test func encryptsSnapshotAndReadsOnlyForItsVerifiedContext() async throws {
        let clock = MutableOfflineTestClock()
        let vault = InMemoryOfflineKeyVault()
        let scope = try await makeScope(vault: vault)
        let signing = OfflineTestGrantSigner()
        let grant = try signing.receipt(scope: scope, clock: clock)
        let container = try makeContainer()
        let store = EncryptedOfflineSnapshotStore(container: container, keyVault: vault, clock: clock)
        let plaintext = Data("synthetic-academic-canary-7e18".utf8)

        try await store.save(
            OfflineSnapshotDraft(scope: scope, allowlistedPayload: plaintext),
            grant: grant
        )

        let persisted = try ModelContext(container).fetch(FetchDescriptor<OfflineEncryptedSnapshotRecord>())
        #expect(persisted.count == 1)
        #expect(persisted[0].sealedPayload != plaintext)
        #expect(persisted[0].sealedPayload.range(of: plaintext) == nil)

        let stored = try await store.read(scope: scope)
        #expect(stored?.payload == plaintext)
        #expect(stored?.isFresh(using: clock) == true)
        clock.advance(by: 24 * 60 * 60)
        #expect(stored?.isFresh(using: clock) == false)

        let otherInstitution = try OfflineSnapshotScope(
            userID: scope.userID,
            sessionID: scope.sessionID,
            deviceThumbprint: scope.deviceThumbprint,
            institutionID: UUID().uuidString.lowercased(),
            role: scope.role,
            studentID: scope.studentID,
            contextRevision: scope.contextRevision,
            module: scope.module,
            filters: scope.filters
        )
        #expect(try await store.read(scope: otherInstitution) == nil)
    }

    @Test func rejectsGrantAfterEightHoursWithoutUsingWallClock() async throws {
        let clock = MutableOfflineTestClock()
        let vault = InMemoryOfflineKeyVault()
        let scope = try await makeScope(vault: vault)
        let signing = OfflineTestGrantSigner()
        let grant = try signing.receipt(scope: scope, clock: clock)
        let store = EncryptedOfflineSnapshotStore(container: try makeContainer(), keyVault: vault, clock: clock)
        try await store.save(
            OfflineSnapshotDraft(scope: scope, allowlistedPayload: Data("synthetic".utf8)),
            grant: grant
        )

        clock.advance(by: 8 * 60 * 60)
        await #expect(throws: OfflinePersistenceError.expiredGrant) {
            try await store.read(scope: scope)
        }
    }

    @Test func grantExpiryUsesBackendValidationTimeRatherThanReceiptTime() async throws {
        let clock = MutableOfflineTestClock()
        let vault = InMemoryOfflineKeyVault()
        let scope = try await makeScope(vault: vault)
        let signing = OfflineTestGrantSigner()
        let verifiedAt = signing.serverTime.addingTimeInterval(100)
        let receipt = try OfflineGrantVerifier(clock: clock).verifyOnline(
            signing.compactGrant(for: scope),
            keySet: signing.keySet,
            expectedScope: scope,
            backendIssuedAt: verifiedAt
        )
        let verifier = OfflineGrantVerifier(clock: clock)

        clock.advance(by: 8 * 60 * 60 - 100 - 1)
        try verifier.verifyForOfflineUse(receipt, expectedScope: scope)
        clock.advance(by: 1)
        #expect(throws: OfflinePersistenceError.expiredGrant) {
            try verifier.verifyForOfflineUse(receipt, expectedScope: scope)
        }
    }

    @Test func snapshotRetentionExpiresIndependentlyOfGrantAndPurgesKeyFirst() async throws {
        let clock = MutableOfflineTestClock()
        let vault = InMemoryOfflineKeyVault()
        let scope = try await makeScope(vault: vault)
        let signing = OfflineTestGrantSigner()
        let grant = try signing.receipt(scope: scope, clock: clock)
        let container = try makeContainer()
        let store = EncryptedOfflineSnapshotStore(container: container, keyVault: vault, clock: clock)
        try await store.save(
            OfflineSnapshotDraft(scope: scope, allowlistedPayload: Data("synthetic".utf8)),
            grant: grant
        )

        clock.advance(by: 7 * 24 * 60 * 60)
        #expect(try await store.read(scope: scope) == nil)
        #expect(await vault.hasPartitionKey(for: scope) == false)
        #expect(try ModelContext(container).fetch(FetchDescriptor<OfflineEncryptedSnapshotRecord>()).isEmpty)
    }

    @Test func snapshotRetentionUsesBackendSignedGrantTimeInsteadOfCallerTimestamp() async throws {
        let clock = MutableOfflineTestClock()
        let vault = InMemoryOfflineKeyVault()
        let scope = try await makeScope(vault: vault)
        let signing = OfflineTestGrantSigner()
        let grant = try signing.receipt(scope: scope, clock: clock)
        let container = try makeContainer()
        let store = EncryptedOfflineSnapshotStore(container: container, keyVault: vault, clock: clock)

        // Draft has no caller-supplied timestamp. Even a future client clock value
        // cannot be passed into save to extend freshness or the seven-day ceiling.
        try await store.save(
            OfflineSnapshotDraft(scope: scope, allowlistedPayload: Data("synthetic-retention".utf8)),
            grant: grant
        )

        let stored = try #require(try await store.read(scope: scope))
        #expect(stored.downloadedAt == Date(timeIntervalSince1970: TimeInterval(grant.claims.iat)))
        #expect(stored.retentionExpiresAt == Date(timeIntervalSince1970: TimeInterval(grant.claims.iat + 7 * 24 * 60 * 60)))
    }

    @Test func replacingGrantDoesNotReanchorSnapshotRetention() async throws {
        let clock = MutableOfflineTestClock()
        let vault = InMemoryOfflineKeyVault()
        let scope = try await makeScope(vault: vault)
        let signing = OfflineTestGrantSigner()
        let originalGrant = try signing.receipt(scope: scope, clock: clock)
        let store = EncryptedOfflineSnapshotStore(container: try makeContainer(), keyVault: vault, clock: clock)
        try await store.save(
            OfflineSnapshotDraft(scope: scope, allowlistedPayload: Data("synthetic-retention".utf8)),
            grant: originalGrant
        )

        let elapsedBeforeReplacement: TimeInterval = 7 * 24 * 60 * 60 - 3 * 60 * 60
        clock.advance(by: elapsedBeforeReplacement)
        let backendTimestamp = signing.serverTime.addingTimeInterval(elapsedBeforeReplacement - 120)
        try await store.replaceGrant(
            scope: scope,
            compactJWS: signing.compactGrant(for: scope, issuedAt: backendTimestamp),
            keySet: signing.keySet,
            backendIssuedAt: backendTimestamp
        )

        // A caller timestamp accepted within the verifier's tolerance cannot reset the
        // existing monotonic anchor. At exactly seven days from the original save,
        // the fresh grant remains valid but the snapshot is no longer reusable.
        clock.advance(by: 3 * 60 * 60)
        #expect(try await store.read(scope: scope) == nil)
        #expect(await vault.hasPartitionKey(for: scope) == false)
    }

    @Test func grantReplacementAfterRebootCannotRecreateRetentionContinuity() async throws {
        let clock = MutableOfflineTestClock()
        let vault = InMemoryOfflineKeyVault()
        let scope = try await makeScope(vault: vault)
        let signing = OfflineTestGrantSigner()
        let originalGrant = try signing.receipt(scope: scope, clock: clock)
        let store = EncryptedOfflineSnapshotStore(container: try makeContainer(), keyVault: vault, clock: clock)
        try await store.save(
            OfflineSnapshotDraft(scope: scope, allowlistedPayload: Data("synthetic".utf8)),
            grant: originalGrant
        )

        clock.reboot()
        let replacementGrant = try signing.receipt(scope: scope, clock: clock)
        await #expect(throws: OfflinePersistenceError.unavailableProtection) {
            try await store.replaceGrant(
                scope: scope,
                compactJWS: replacementGrant.compactJWS,
                keySet: signing.keySet,
                backendIssuedAt: signing.serverTime
            )
        }
        #expect(await vault.hasPartitionKey(for: scope))
    }

    @Test func invalidationFailureKeepsStoreAccessBlocked() async throws {
        let clock = MutableOfflineTestClock()
        let vault = InMemoryOfflineKeyVault()
        let scope = try await makeScope(vault: vault)
        let signing = OfflineTestGrantSigner()
        let grant = try signing.receipt(scope: scope, clock: clock)
        let store = EncryptedOfflineSnapshotStore(container: try makeContainer(), keyVault: vault, clock: clock)
        try await store.save(
            OfflineSnapshotDraft(scope: scope, allowlistedPayload: Data("synthetic".utf8)),
            grant: grant
        )

        await vault.failNextInvalidateAll()
        await #expect(throws: OfflinePersistenceError.keyUnavailable) {
            try await store.invalidateAll()
        }
        await #expect(throws: OfflinePersistenceError.offlineAccessBlocked) {
            try await store.read(scope: scope)
        }
    }

    @Test func authorizationSequenceAllowsStoreAndActivatesOnlyAfterCurrentValidation() async throws {
        let vault = InMemoryOfflineKeyVault()
        let scope = try await makeScope(vault: vault)
        let store = EncryptedOfflineSnapshotStore(container: try makeContainer(), keyVault: vault)
        var runtimeGeneration: UInt64 = 12
        var runtimeGateOpen = false

        let authorized = await OfflineBackendAuthorizationSequence.authorize(
            expectedGeneration: runtimeGeneration,
            currentGeneration: { runtimeGeneration },
            waitForInvalidation: { true },
            storageGeneration: { await store.authorizationGeneration() },
            allowStoreAccess: { generation in
                await store.allowAccessAfterBackendValidation(expectedGeneration: generation)
            },
            activate: { runtimeGateOpen = true }
        )

        #expect(authorized)
        #expect(runtimeGateOpen)
        #expect(try await store.read(scope: scope) == nil)
    }

    @Test func authorizationResumedAfterInvalidationWaitDoesNotOpenRuntimeOrStoreGate() async throws {
        let vault = InMemoryOfflineKeyVault()
        let scope = try await makeScope(vault: vault)
        let store = EncryptedOfflineSnapshotStore(container: try makeContainer(), keyVault: vault)
        let authorizationWait = AsyncTestSuspensionPoint()
        await vault.suspendNextInvalidateAll()
        var runtimeGeneration: UInt64 = 20
        var runtimeGateOpen = false
        var invalidationTask: Task<Void, Error>?

        let authorizationTask = Task { @MainActor in
            await OfflineBackendAuthorizationSequence.authorize(
                expectedGeneration: runtimeGeneration,
                currentGeneration: { runtimeGeneration },
                waitForInvalidation: {
                    await authorizationWait.suspend()
                    do {
                        try await invalidationTask?.value
                        return true
                    } catch {
                        return false
                    }
                },
                storageGeneration: { await store.authorizationGeneration() },
                allowStoreAccess: { generation in
                    await store.allowAccessAfterBackendValidation(expectedGeneration: generation)
                },
                activate: { runtimeGateOpen = true }
            )
        }

        await authorizationWait.waitUntilSuspended()
        runtimeGeneration &+= 1
        invalidationTask = Task { try await store.invalidateAll() }
        await vault.waitUntilInvalidateAllSuspended()
        await vault.resumeSuspendedInvalidation()
        try await invalidationTask?.value
        await authorizationWait.resume()

        #expect(await authorizationTask.value == false)
        #expect(!runtimeGateOpen)
        await #expect(throws: OfflinePersistenceError.offlineAccessBlocked) {
            try await store.read(scope: scope)
        }
    }

    @Test func authorizationResumedDuringStoreAllowRejectsInvalidatedStorageGeneration() async throws {
        let vault = InMemoryOfflineKeyVault()
        let scope = try await makeScope(vault: vault)
        let store = EncryptedOfflineSnapshotStore(container: try makeContainer(), keyVault: vault)
        let allowCall = AsyncTestSuspensionPoint()
        await vault.suspendNextInvalidateAll()
        var runtimeGeneration: UInt64 = 30
        var runtimeGateOpen = false

        let authorizationTask = Task { @MainActor in
            await OfflineBackendAuthorizationSequence.authorize(
                expectedGeneration: runtimeGeneration,
                currentGeneration: { runtimeGeneration },
                waitForInvalidation: { true },
                storageGeneration: { await store.authorizationGeneration() },
                allowStoreAccess: { generation in
                    await allowCall.suspend()
                    return await store.allowAccessAfterBackendValidation(expectedGeneration: generation)
                },
                activate: { runtimeGateOpen = true }
            )
        }

        await allowCall.waitUntilSuspended()
        runtimeGeneration &+= 1
        let invalidationTask = Task { try await store.invalidateAll() }
        await vault.waitUntilInvalidateAllSuspended()
        await allowCall.resume()

        #expect(await authorizationTask.value == false)
        #expect(!runtimeGateOpen)
        await vault.resumeSuspendedInvalidation()
        try await invalidationTask.value
        await #expect(throws: OfflinePersistenceError.offlineAccessBlocked) {
            try await store.read(scope: scope)
        }
    }

    @Test func rebootWithoutBackendTimeContinuityFailsClosed() async throws {
        let clock = MutableOfflineTestClock()
        let vault = InMemoryOfflineKeyVault()
        let scope = try await makeScope(vault: vault)
        let signing = OfflineTestGrantSigner()
        let grant = try signing.receipt(scope: scope, clock: clock)
        let store = EncryptedOfflineSnapshotStore(container: try makeContainer(), keyVault: vault, clock: clock)
        try await store.save(
            OfflineSnapshotDraft(scope: scope, allowlistedPayload: Data("synthetic".utf8)),
            grant: grant
        )

        clock.reboot()
        await #expect(throws: OfflinePersistenceError.unavailableProtection) {
            try await store.read(scope: scope)
        }
    }

    @Test func unauthorizedResponseBlocksAcrossStoreInstancesUntilBackendRevalidation() async throws {
        let clock = MutableOfflineTestClock()
        let vault = InMemoryOfflineKeyVault()
        let scope = try await makeScope(vault: vault)
        let signing = OfflineTestGrantSigner()
        let grant = try signing.receipt(scope: scope, clock: clock)
        let container = try makeContainer()
        let store = EncryptedOfflineSnapshotStore(container: container, keyVault: vault, clock: clock)
        let payload = Data("synthetic-authorized-snapshot".utf8)
        try await store.save(
            OfflineSnapshotDraft(scope: scope, allowlistedPayload: payload),
            grant: grant
        )

        try await store.authorizationRejected(statusCode: 401, scope: scope)
        let recreatedStore = EncryptedOfflineSnapshotStore(container: container, keyVault: vault, clock: clock)
        await #expect(throws: OfflinePersistenceError.authorizationRevalidationRequired) {
            try await recreatedStore.read(scope: scope)
        }

        let backendIssuedAt = signing.serverTime.addingTimeInterval(30)
        try await recreatedStore.replaceGrant(
            scope: scope,
            compactJWS: signing.compactGrant(for: scope, issuedAt: backendIssuedAt),
            keySet: signing.keySet,
            backendIssuedAt: backendIssuedAt
        )
        #expect(try await recreatedStore.read(scope: scope)?.payload == payload)

        try await recreatedStore.authorizationRejected(statusCode: 403, scope: scope)
        #expect(try await recreatedStore.read(scope: scope) == nil)
        #expect(await vault.hasPartitionKey(for: scope) == false)
    }

    @Test func tamperedCiphertextInvalidatesPartitionKeyAndSnapshot() async throws {
        let clock = MutableOfflineTestClock()
        let vault = InMemoryOfflineKeyVault()
        let scope = try await makeScope(vault: vault)
        let signing = OfflineTestGrantSigner()
        let grant = try signing.receipt(scope: scope, clock: clock)
        let container = try makeContainer()
        let store = EncryptedOfflineSnapshotStore(container: container, keyVault: vault, clock: clock)
        try await store.save(
            OfflineSnapshotDraft(scope: scope, allowlistedPayload: Data("synthetic".utf8)),
            grant: grant
        )

        let context = ModelContext(container)
        let record = try #require(context.fetch(FetchDescriptor<OfflineEncryptedSnapshotRecord>()).first)
        record.sealedPayload[record.sealedPayload.count - 1] ^= 0x01
        try context.save()

        #expect(try await store.read(scope: scope) == nil)
        #expect(try context.fetch(FetchDescriptor<OfflineEncryptedSnapshotRecord>()).isEmpty)
        #expect(await vault.hasPartitionKey(for: scope) == false)
    }

    @Test func persistentStoreAndSidecarsAreExcludedFromBackupAndContainNoPlaintext() async throws {
        let clock = MutableOfflineTestClock()
        let vault = InMemoryOfflineKeyVault()
        let scope = try await makeScope(vault: vault)
        let signing = OfflineTestGrantSigner()
        let grant = try signing.receipt(scope: scope, clock: clock)
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("LuminoOfflinePersistence-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        var directoryURL = directory
        var directoryValues = URLResourceValues()
        directoryValues.isExcludedFromBackup = true
        try directoryURL.setResourceValues(directoryValues)

        let storeURL = directory.appendingPathComponent("EncryptedSnapshots.store")
        let schema = Schema([OfflineEncryptedSnapshotRecord.self])
        let configuration = ModelConfiguration(
            "PersistentOfflinePersistenceTests",
            schema: schema,
            url: storeURL,
            allowsSave: true,
            cloudKitDatabase: .none
        )
        let container = try ModelContainer(for: schema, configurations: [configuration])
        let store = EncryptedOfflineSnapshotStore(container: container, keyVault: vault, clock: clock, storeURL: storeURL)
        let plaintext = Data("persisted-synthetic-academic-canary-b01c".utf8)
        try await store.save(
            OfflineSnapshotDraft(scope: scope, allowlistedPayload: plaintext),
            grant: grant
        )

        let directoryContents = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        #expect(directoryContents.contains(where: { $0.lastPathComponent == storeURL.lastPathComponent }))
        for fileURL in directoryContents where FileManager.default.fileExists(atPath: fileURL.path) {
            let bytes = try Data(contentsOf: fileURL)
            #expect(bytes.range(of: plaintext) == nil)
            let values = try fileURL.resourceValues(forKeys: [.isExcludedFromBackupKey, .fileProtectionKey])
            #expect(values.isExcludedFromBackup == true)
            #if targetEnvironment(simulator)
            // Simulator does not model the device lock/passcode data-protection class.
            #expect(values.fileProtection == .complete || values.fileProtection == .completeUntilFirstUserAuthentication)
            #else
            #expect(values.fileProtection == .complete)
            #endif
        }
        let directoryResourceValues = try directory.resourceValues(forKeys: [.isExcludedFromBackupKey, .fileProtectionKey])
        #expect(directoryResourceValues.isExcludedFromBackup == true)
        #if !targetEnvironment(simulator)
        #expect(directoryResourceValues.fileProtection == .complete)
        #endif
    }

    #if !targetEnvironment(simulator)
    @Test func physicalKeyVaultRequiresPasscodeBoundKeychainAndSecureEnclaveProof() async throws {
        let testBundleIdentifier = "com.wokant.LuminoStudy.OfflinePersistenceTests.\(UUID().uuidString)"
        let vault = KeychainOfflineKeyVault(bundleIdentifier: testBundleIdentifier)
        defer { Task { try? await vault.invalidateAll() } }
        let scope = try await makeScope(vault: vault)
        let tag = try await vault.partitionTag(for: scope)
        let keys = try await vault.keys(for: tag)
        #expect(keys.dataEncryptionKey.count == 32)
        #expect(keys.partitionIndexKey.count == 32)

        let service = "\(testBundleIdentifier).offline-persistence"
        var item: CFTypeRef?
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: "offline-index-v1",
            kSecReturnAttributes as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        #expect(SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess)
        let attributes = try #require(item as? [String: Any])
        #expect((attributes[kSecAttrAccessible as String] as? String) == (kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly as String))
        #expect((attributes[kSecAttrSynchronizable as String] as? Bool) != true)

        let jwk = try await vault.devicePublicJWK()
        let proofPayload = Data("synthetic-device-proof".utf8)
        let signature = try await vault.signDeviceProof(proofPayload)
        let publicKeyBytes = Data([0x04]) + Self.decodeBase64URL(jwk.x) + Self.decodeBase64URL(jwk.y)
        let publicKey = try P256.Signing.PublicKey(x963Representation: publicKeyBytes)
        let proof = try P256.Signing.ECDSASignature(rawRepresentation: signature)
        #expect(publicKey.isValidSignature(proof, for: proofPayload))

        let keyQuery: [String: Any] = [
            kSecClass as String: kSecClassKey,
            kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
            kSecAttrApplicationTag as String: Data("\(testBundleIdentifier).offline-pop.es256.v1".utf8),
            kSecReturnAttributes as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var keyItem: CFTypeRef?
        #expect(SecItemCopyMatching(keyQuery as CFDictionary, &keyItem) == errSecSuccess)
        let keyAttributes = try #require(keyItem as? [String: Any])
        #expect((keyAttributes[kSecAttrTokenID as String] as? String) == (kSecAttrTokenIDSecureEnclave as String))

        try await vault.invalidateAll()
        #expect(try await vault.existingPartitionTag(for: scope) == nil)
    }
    #endif

    @Test func verifierRejectsContextChangesAndUnexpectedKeySet() async throws {
        let clock = MutableOfflineTestClock()
        let vault = InMemoryOfflineKeyVault()
        let scope = try await makeScope(vault: vault)
        let signing = OfflineTestGrantSigner()
        let compact = try signing.compactGrant(for: scope)
        let verifier = OfflineGrantVerifier(clock: clock)
        let receipt = try verifier.verifyOnline(
            compact,
            keySet: signing.keySet,
            expectedScope: scope,
            backendIssuedAt: signing.serverTime
        )
        try verifier.verifyForOfflineUse(receipt, expectedScope: scope)

        let changedInstitution = try OfflineSnapshotScope(
            userID: scope.userID,
            sessionID: scope.sessionID,
            deviceThumbprint: scope.deviceThumbprint,
            institutionID: UUID().uuidString.lowercased(),
            role: scope.role,
            studentID: scope.studentID,
            contextRevision: scope.contextRevision,
            module: scope.module
        )
        #expect(throws: OfflinePersistenceError.contextMismatch) {
            try verifier.verifyForOfflineUse(receipt, expectedScope: changedInstitution)
        }

        let unknownKeySet = OfflineGrantKeySet(keys: [])
        #expect(throws: OfflinePersistenceError.invalidGrant) {
            try verifier.verifyOnline(compact, keySet: unknownKeySet, expectedScope: scope, backendIssuedAt: signing.serverTime)
        }
    }

    private func makeContainer() throws -> ModelContainer {
        let schema = Schema([OfflineEncryptedSnapshotRecord.self])
        let configuration = ModelConfiguration("OfflinePersistenceTests", schema: schema, isStoredInMemoryOnly: true)
        return try ModelContainer(for: schema, configurations: [configuration])
    }

    private func authorizeStoreAccess(_ store: EncryptedOfflineSnapshotStore) async {
        let generation = await store.authorizationGeneration()
        #expect(await store.allowAccessAfterBackendValidation(expectedGeneration: generation))
    }

    private func makeScope(vault: any OfflineKeyVault) async throws -> OfflineSnapshotScope {
        let jwk = try await vault.devicePublicJWK()
        return try OfflineSnapshotScope(
            userID: "11111111-1111-4111-8111-111111111111",
            sessionID: "22222222-2222-4222-8222-222222222222",
            deviceThumbprint: OfflineGrantVerifier.thumbprint(for: jwk),
            institutionID: "33333333-3333-4333-8333-333333333333",
            role: "STUDENT",
            studentID: "44444444-4444-4444-8444-444444444444",
            contextRevision: String(repeating: "A", count: 43),
            module: .attendance,
            filters: ["academicPeriodId": "55555555-5555-4555-8555-555555555555"]
        )
    }

    private func makeUnfilteredScope(
        vault: any OfflineKeyVault,
        module: OfflineAcademicModule
    ) async throws -> OfflineSnapshotScope {
        let jwk = try await vault.devicePublicJWK()
        return try OfflineSnapshotScope(
            userID: "11111111-1111-4111-8111-111111111111",
            sessionID: "22222222-2222-4222-8222-222222222222",
            deviceThumbprint: OfflineGrantVerifier.thumbprint(for: jwk),
            institutionID: "33333333-3333-4333-8333-333333333333",
            role: "STUDENT",
            studentID: "44444444-4444-4444-8444-444444444444",
            contextRevision: String(repeating: "A", count: 43),
            module: module
        )
    }

    private static func decodeBase64URL(_ value: String) -> Data {
        let base64 = value.replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        return Data(base64Encoded: base64 + String(repeating: "=", count: (4 - base64.count % 4) % 4)) ?? Data()
    }
}

private final class MutableOfflineTestClock: OfflineMonotonicClock, @unchecked Sendable {
    private let lock = NSLock()
    private var currentUptime: TimeInterval = 1_000
    private var currentBootID = "test-boot-1"

    var uptime: TimeInterval { lock.withLock { currentUptime } }
    var bootSessionID: String? { lock.withLock { currentBootID } }

    func advance(by interval: TimeInterval) { lock.withLock { currentUptime += interval } }
    func reboot() {
        lock.withLock {
            currentUptime = 10
            currentBootID = UUID().uuidString
        }
    }
}

private actor InMemoryOfflineKeyVault: OfflineKeyVault {
    private let indexKey = Data(repeating: 0x31, count: 32)
    private let deviceKey: P256.Signing.PrivateKey
    private var partitionKeys: [Data: Data] = [:]
    private var failInvalidationAll = false
    private var suspendNextInvalidationAll = false
    private var invalidationAllSuspended = false
    private var invalidationContinuation: CheckedContinuation<Void, Never>?
    private var invalidationWaiters: [CheckedContinuation<Void, Never>] = []

    init() { deviceKey = P256.Signing.PrivateKey() }

    func partitionTag(for scope: OfflineSnapshotScope) async throws -> Data {
        Data(HMAC<SHA256>.authenticationCode(for: scope.canonicalData, using: SymmetricKey(data: indexKey)))
    }

    func existingPartitionTag(for scope: OfflineSnapshotScope) async throws -> Data? {
        try await partitionTag(for: scope)
    }

    func keys(for partitionTag: Data) async throws -> OfflineKeyMaterial {
        let dataKey: Data
        if let existing = partitionKeys[partitionTag] {
            dataKey = existing
        } else {
            dataKey = try SecureRandom.bytes(count: 32)
        }
        partitionKeys[partitionTag] = dataKey
        return OfflineKeyMaterial(dataEncryptionKey: dataKey, partitionIndexKey: indexKey)
    }

    func existingKeys(for partitionTag: Data) async throws -> OfflineKeyMaterial? {
        guard let dataKey = partitionKeys[partitionTag] else { return nil }
        return OfflineKeyMaterial(dataEncryptionKey: dataKey, partitionIndexKey: indexKey)
    }

    func invalidate(partitionTag: Data) async throws { partitionKeys.removeValue(forKey: partitionTag) }
    func invalidateAll() async throws {
        if suspendNextInvalidationAll {
            suspendNextInvalidationAll = false
            await withCheckedContinuation { continuation in
                invalidationContinuation = continuation
                invalidationAllSuspended = true
                invalidationWaiters.forEach { $0.resume() }
                invalidationWaiters.removeAll()
            }
        }
        if failInvalidationAll {
            failInvalidationAll = false
            throw OfflinePersistenceError.keyUnavailable
        }
        partitionKeys.removeAll()
    }

    func failNextInvalidateAll() { failInvalidationAll = true }
    func suspendNextInvalidateAll() { suspendNextInvalidationAll = true }
    func waitUntilInvalidateAllSuspended() async {
        guard !invalidationAllSuspended else { return }
        await withCheckedContinuation { invalidationWaiters.append($0) }
    }
    func resumeSuspendedInvalidation() {
        invalidationContinuation?.resume()
        invalidationContinuation = nil
    }

    func devicePublicJWK() async throws -> OfflinePublicJWK {
        let representation = deviceKey.publicKey.x963Representation
        return OfflinePublicJWK(
            kty: "EC",
            crv: "P-256",
            x: Self.base64URL(representation.subdata(in: 1..<33)),
            y: Self.base64URL(representation.subdata(in: 33..<65))
        )
    }

    func signDeviceProof(_ payload: Data) async throws -> Data {
        try deviceKey.signature(for: payload).rawRepresentation
    }

    func hasPartitionKey(for scope: OfflineSnapshotScope) async -> Bool {
        let tag = try? await partitionTag(for: scope)
        return tag.flatMap { partitionKeys[$0] } != nil
    }

    private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
}

private actor AsyncTestSuspensionPoint {
    private var hasSuspended = false
    private var suspensionContinuation: CheckedContinuation<Void, Never>?
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func suspend() async {
        await withCheckedContinuation { continuation in
            suspensionContinuation = continuation
            hasSuspended = true
            waiters.forEach { $0.resume() }
            waiters.removeAll()
        }
    }

    func waitUntilSuspended() async {
        guard !hasSuspended else { return }
        await withCheckedContinuation { waiters.append($0) }
    }

    func resume() {
        suspensionContinuation?.resume()
        suspensionContinuation = nil
    }
}

private struct GradesRepositoryFixture {
    let responseData: Data
    let context: StudentDashboardContext
    let hint: PortalContext
    let yearID: String
    let periodID: String
    let receipt: OfflineGrantReceipt
    let scope: OfflineSnapshotScope
    let cachedGrades: StudentGrades
}

private struct AttendanceRepositoryFixture {
    let responseData: Data
    let context: StudentDashboardContext
    let hint: PortalContext
    let yearID: String
    let periodID: String
    let filters: [String: String]
    let receipt: OfflineGrantReceipt
    let scope: OfflineSnapshotScope
    let cachedAttendance: StudentAttendance
}

private func attendanceRepositoryFixture() throws -> AttendanceRepositoryFixture {
    let userID = "11111111-1111-4111-8111-111111111111"
    let schoolID = "22222222-2222-4222-8222-222222222222"
    let yearID = "33333333-3333-4333-8333-333333333333"
    let periodID = "44444444-4444-4444-8444-444444444444"
    let hint = PortalContext(profileID: userID, schoolID: schoolID, role: .student)
    let context = StudentDashboardContext(schoolId: schoolID, academicYearId: yearID, offlineSelectionHint: hint)
    let filters = ["academicYearId": yearID, "academicPeriodId": periodID]
    let responseData = Data(#"""
    {
      "enrollment":{"id":"55555555-5555-4555-8555-555555555555","academicYear":{"id":"33333333-3333-4333-8333-333333333333","name":"Synthetic School Year"},"classroom":{"id":"66666666-6666-4666-8666-666666666666","name":"Synthetic 9A","gradeLevel":"9"}},
      "academicYear":{"id":"33333333-3333-4333-8333-333333333333","name":"Synthetic School Year"},
      "periods":[{"id":"44444444-4444-4444-8444-444444444444","name":"Synthetic Attendance Period","startsOn":"2026-08-01T00:00:00Z","endsOn":"2026-12-20T23:59:59Z","isClosed":false}],
      "items":[{"id":"77777777-7777-4777-8777-777777777777","attendanceDate":"2026-12-02T00:00:00Z","status":"ABSENT","note":"Synthetic note","teachingAssignment":{"id":"88888888-8888-4888-8888-888888888888","subject":{"id":"99999999-9999-4999-8999-999999999999","name":"Synthetic Mathematics","code":"MAT-9"},"teacher":{"user":{"firstName":"Synthetic","lastName":"Teacher"}}}}],
      "summary":{"total":1,"present":0,"absent":1,"late":0,"justified":0,"attendancePercentage":0}
    }
    """#.utf8)
    let signer = OfflineTestGrantSigner()
    let thumbprint = OfflineGrantVerifier.thumbprint(for: signer.publicJWK)
    let scope = try OfflineSnapshotScope(
        userID: userID,
        sessionID: "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa",
        deviceThumbprint: thumbprint,
        institutionID: schoolID,
        role: MobileRole.student.rawValue,
        studentID: "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb",
        contextRevision: String(repeating: "A", count: 43),
        module: .attendance,
        filters: filters
    )
    let receipt = try signer.receipt(scope: scope, clock: MutableOfflineTestClock())
    let cached = StudentAttendance(
        hasActiveEnrollment: true,
        academicYearName: nil,
        periods: [StudentAcademicPeriod(id: periodID, name: "Synthetic Attendance Period", startsOn: "2026-08-01", endsOn: "2026-12-20", isClosed: false)],
        items: [StudentAttendanceItem(id: "77777777-7777-4777-8777-777777777777", attendanceDate: "2026-12-02", status: "ABSENT", note: nil, subjectName: "Synthetic Mathematics", teacherName: "")],
        summary: StudentAttendanceSummary(total: 1, present: 0, absent: 1, late: 0, justified: 0, attendancePercentage: 0),
        isOfflineSnapshot: true,
        offlineSnapshotUpdatedAt: Date(timeIntervalSince1970: 1_800_000_000),
        offlineSnapshotIsFresh: true,
        offlineSnapshotPeriodId: periodID
    )
    return AttendanceRepositoryFixture(
        responseData: responseData,
        context: context,
        hint: hint,
        yearID: yearID,
        periodID: periodID,
        filters: filters,
        receipt: receipt,
        scope: scope,
        cachedAttendance: cached
    )
}

private func makeAttendanceRepository(
    http: any HTTPClient,
    cache: any StudentAttendanceOfflineCache,
    receiptSource: any OfflineGrantReceiptSource
) -> StudentDashboardRemoteRepository {
    StudentDashboardRemoteRepository(
        httpClient: http,
        authenticationRepository: GradesRepositoryTestAuthentication(),
        offlineGrantSource: receiptSource,
        attendanceOfflineCache: cache
    )
}

private func gradesRepositoryFixture() throws -> GradesRepositoryFixture {
    let userID = "11111111-1111-4111-8111-111111111111"
    let schoolID = "22222222-2222-4222-8222-222222222222"
    let yearID = "33333333-3333-4333-8333-333333333333"
    let periodID = "44444444-4444-4444-8444-444444444444"
    let hint = PortalContext(profileID: userID, schoolID: schoolID, role: .student)
    let context = StudentDashboardContext(schoolId: schoolID, academicYearId: yearID, offlineSelectionHint: hint)
    let responseData = Data(#"""
    {
      "enrollment":{"id":"55555555-5555-4555-8555-555555555555","academicYear":{"id":"33333333-3333-4333-8333-333333333333","name":"DO_NOT_PERSIST_YEAR"},"classroom":{"id":"66666666-6666-4666-8666-666666666666","name":"DO_NOT_PERSIST_CLASS"}},
      "academicYear":{"id":"33333333-3333-4333-8333-333333333333","name":"DO_NOT_PERSIST_YEAR"},
      "periods":[{"id":"44444444-4444-4444-8444-444444444444","name":"Synthetic Period","startsOn":"2026-01-01","endsOn":"2026-06-30","isClosed":false}],
      "items":[{"id":"77777777-7777-4777-8777-777777777777","score":"4.50","comment":"DO_NOT_PERSIST_COMMENT","enrollment":{"id":"55555555-5555-4555-8555-555555555555","academicYear":{"id":"33333333-3333-4333-8333-333333333333","name":"DO_NOT_PERSIST_YEAR"},"classroom":{"id":"66666666-6666-4666-8666-666666666666","name":"DO_NOT_PERSIST_CLASS"}},"assessment":{"id":"88888888-8888-4888-8888-888888888888","name":"DO_NOT_PERSIST_ASSESSMENT","createdAt":"2026-02-03T12:00:00Z","weight":"20.00","maxScore":"5.00","academicPeriod":{"id":"44444444-4444-4444-8444-444444444444","name":"Synthetic Period"},"teachingAssignment":{"id":"99999999-9999-4999-8999-999999999999","subject":{"id":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa","name":"Synthetic Mathematics","code":"MAT-9"},"classroom":{"id":"66666666-6666-4666-8666-666666666666","name":"DO_NOT_PERSIST_CLASS"},"teacher":{"user":{"firstName":"DO_NOT_PERSIST_TEACHER","lastName":"Teacher"}}}}}],
      "summary":[{"periodId":"44444444-4444-4444-8444-444444444444","period":"Synthetic Period","weightedAverage":"4.50"}]
    }
    """#.utf8)
    let response = try JSONDecoder().decode(ApiStudentGradesResponseDto.self, from: responseData)
    let signing = OfflineTestGrantSigner()
    let clock = MutableOfflineTestClock()
    let publicKey = signing.publicJWK
    let scope = try OfflineSnapshotScope(
        userID: userID,
        sessionID: "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb",
        deviceThumbprint: OfflineGrantVerifier.thumbprint(for: publicKey),
        institutionID: schoolID,
        role: "STUDENT",
        studentID: userID,
        contextRevision: String(repeating: "A", count: 43),
        module: .grades,
        filters: ["academicYearId": yearID, "academicPeriodId": periodID]
    )
    let receipt = try signing.receipt(scope: scope, clock: clock)
    let cachedGrades = try OfflineGradesCodec.decode(
        OfflineGradesCodec.encode(response),
        downloadedAt: Date(timeIntervalSince1970: 1_800_000_000),
        isFresh: false
    )
    return GradesRepositoryFixture(
        responseData: responseData,
        context: context,
        hint: hint,
        yearID: yearID,
        periodID: periodID,
        receipt: receipt,
        scope: scope,
        cachedGrades: cachedGrades
    )
}

private func makeGradesRepository(
    http: any HTTPClient,
    cache: any StudentGradesOfflineCache,
    receiptSource: any OfflineGrantReceiptSource,
    authentication: any AuthenticationRepository = GradesRepositoryTestAuthentication(),
    authenticationChallengeHandler: @escaping @Sendable () async -> Void = {}
) throws -> StudentDashboardRemoteRepository {
    return StudentDashboardRemoteRepository(
        httpClient: http,
        authenticationRepository: authentication,
        offlineGrantSource: receiptSource,
        gradesOfflineCache: cache,
        authenticationChallengeHandler: authenticationChallengeHandler
    )
}

private actor TransientRefreshTestAuthentication: AuthenticationRepository {
    private(set) var refreshCalls = 0

    func login(_ credentials: LoginCredentials) async throws -> AuthenticatedUserSnapshot {
        throw AuthenticationError.noActiveSession
    }
    func restoreSession() async throws -> AuthenticatedUserSnapshot? { nil }
    func currentUser() async -> AuthenticatedUserSnapshot? { nil }
    func validAccessToken() async throws -> String { "synthetic-stale-access-token" }
    func refreshAccessToken(afterUnauthorizedAccessToken token: String) async throws -> String {
        refreshCalls += 1
        throw AuthenticationError.networkUnavailable
    }
    func logout() async throws {}
    func logoutAll() async throws {}
}

private actor OfflineAuthenticationChallengeSpy {
    private(set) var challengeCount = 0
    func record() { challengeCount += 1 }
    func count() -> Int { challengeCount }
}

private struct GradesRepositoryTestAuthentication: AuthenticationRepository {
    func login(_ credentials: LoginCredentials) async throws -> AuthenticatedUserSnapshot { throw AuthenticationError.noActiveSession }
    func restoreSession() async throws -> AuthenticatedUserSnapshot? { nil }
    func currentUser() async -> AuthenticatedUserSnapshot? { nil }
    func validAccessToken() async throws -> String { "synthetic-grades-access-token" }
    func logout() async throws {}
    func logoutAll() async throws {}
}

private actor GradesOfflineTestHTTPClient: HTTPClient {
    private let response: Data
    private let failure: HTTPClientError?
    private var requests: [APIRequest] = []

    init(response: Data = Data(), error: HTTPClientError? = nil) {
        self.response = response
        self.failure = error
    }

    func send<Response: Decodable & Sendable>(_ request: APIRequest, as type: Response.Type) async throws -> Response {
        requests.append(request)
        if let failure { throw failure }
        return try JSONDecoder().decode(type, from: response)
    }

    func send(_ request: APIRequest) async throws {
        requests.append(request)
        if let failure { throw failure }
    }

    func capturedRequests() -> [APIRequest] { requests }
}

private actor ScriptedOfflineTestHTTPClient: HTTPClient {
    private var failures: [HTTPClientError]
    private var requests: [APIRequest] = []

    init(failures: [HTTPClientError]) { self.failures = failures }

    func send<Response: Decodable & Sendable>(_ request: APIRequest, as type: Response.Type) async throws -> Response {
        requests.append(request)
        guard !failures.isEmpty else { throw HTTPClientError.invalidResponse }
        throw failures.removeFirst()
    }

    func send(_ request: APIRequest) async throws {
        requests.append(request)
        guard !failures.isEmpty else { throw HTTPClientError.invalidResponse }
        throw failures.removeFirst()
    }

    func capturedRequests() -> [APIRequest] { requests }
}

private actor GradesOfflineTestCache: StudentGradesOfflineCache {
    private let cached: StudentGrades?
    private let expectedFilters: [String: String]?
    private let expectedHint: PortalContext?
    private let offlineSession: Bool
    private var reads = 0
    private var failures: [Int] = []
    private var saved: (response: StudentGrades, filters: [String: String], grant: OfflineGrantReceipt, hint: PortalContext)?
    private var latestRead: (filters: [String: String], hint: PortalContext)?

    init(
        cached: StudentGrades? = nil,
        expectedFilters: [String: String]? = nil,
        expectedHint: PortalContext? = nil,
        offlineSession: Bool = false
    ) {
        self.cached = cached
        self.expectedFilters = expectedFilters
        self.expectedHint = expectedHint
        self.offlineSession = offlineSession
    }

    func isOfflineSession() async -> Bool { offlineSession }

    func read(filters: [String: String], matching hint: PortalContext) async -> StudentGrades? {
        reads += 1
        latestRead = (filters, hint)
        guard filters == expectedFilters, hint == expectedHint else { return nil }
        return cached
    }

    func onlineResponseSucceeded(matching hint: PortalContext) async {}

    func save(
        response: ApiStudentGradesResponseDto,
        filters: [String: String],
        grant: OfflineGrantReceipt,
        matching hint: PortalContext
    ) async {
        guard grant.claims.sub == hint.profileID,
              grant.claims.schoolId == hint.schoolID,
              grant.claims.role == hint.role.rawValue,
              grant.claims.modules.contains(where: {
                  $0.module == OfflineAcademicModule.grades.rawValue
                      && $0.methods == ["GET"] && $0.filters == filters
              }),
              let safePayload = try? OfflineGradesCodec.encode(response, filters: filters),
              let safeResponse = try? OfflineGradesCodec.decode(safePayload, downloadedAt: Date(), isFresh: true) else { return }
        saved = (safeResponse, filters, grant, hint)
    }

    func handleAuthorizationFailure(statusCode: Int, filters: [String: String], matching hint: PortalContext) async {
        failures.append(statusCode)
    }

    func savedSnapshot() -> (response: StudentGrades, filters: [String: String], grant: OfflineGrantReceipt, hint: PortalContext)? { saved }
    func lastRead() -> (filters: [String: String], hint: PortalContext)? { latestRead }
    func readCount() -> Int { reads }
    func authorizationFailures() -> [Int] { failures }
}

private actor AttendanceOfflineTestCache: StudentAttendanceOfflineCache {
    private let cached: StudentAttendance?
    private let expectedFilters: [String: String]?
    private let expectedHint: PortalContext?
    private let offlineSession: Bool
    private var reads = 0
    private var failures: [Int] = []
    private var saved: (response: StudentAttendance, filters: [String: String], grant: OfflineGrantReceipt, hint: PortalContext)?
    private var latestRead: (filters: [String: String], hint: PortalContext)?

    init(
        cached: StudentAttendance? = nil,
        expectedFilters: [String: String]? = nil,
        expectedHint: PortalContext? = nil,
        offlineSession: Bool = false
    ) {
        self.cached = cached
        self.expectedFilters = expectedFilters
        self.expectedHint = expectedHint
        self.offlineSession = offlineSession
    }

    func isOfflineSession() async -> Bool { offlineSession }

    func read(filters: [String: String], matching hint: PortalContext) async -> StudentAttendance? {
        reads += 1
        latestRead = (filters, hint)
        guard filters == expectedFilters, hint == expectedHint else { return nil }
        return cached
    }

    func onlineResponseSucceeded(matching hint: PortalContext) async {}

    func save(response: ApiStudentAttendanceResponseDto, filters: [String: String], grant: OfflineGrantReceipt, matching hint: PortalContext) async {
        guard grant.claims.sub == hint.profileID,
              grant.claims.schoolId == hint.schoolID,
              grant.claims.role == hint.role.rawValue,
              grant.claims.modules.contains(where: {
                  $0.module == OfflineAcademicModule.attendance.rawValue
                      && $0.methods == ["GET"] && $0.filters == filters
              }),
              let payload = try? OfflineAttendanceCodec.encode(response, filters: filters),
              let safeResponse = try? OfflineAttendanceCodec.decode(
                  payload,
                  downloadedAt: Date(),
                  isFresh: true,
                  academicPeriodId: filters["academicPeriodId"] ?? ""
              ) else { return }
        saved = (safeResponse, filters, grant, hint)
    }

    func handleAuthorizationFailure(statusCode: Int, filters: [String: String], matching hint: PortalContext) async {
        failures.append(statusCode)
    }

    func savedSnapshot() -> (response: StudentAttendance, filters: [String: String], grant: OfflineGrantReceipt, hint: PortalContext)? { saved }
    func lastRead() -> (filters: [String: String], hint: PortalContext)? { latestRead }
    func readCount() -> Int { reads }
    func authorizationFailures() -> [Int] { failures }
}

private struct GradesOfflineTestReceiptSource: OfflineGrantReceiptSource {
    let receipt: OfflineGrantReceipt

    func receipt(for module: OfflineAcademicModule, filters: [String: String], matching hint: PortalContext) async -> OfflineGrantReceipt? {
        guard receipt.claims.sub == hint.profileID,
              receipt.claims.schoolId == hint.schoolID,
              receipt.claims.modules.contains(where: { $0.module == module.rawValue && $0.filters == filters }) else { return nil }
        return receipt
    }
}

private struct OfflineTestGrantSigner {
    let privateKey = P256.Signing.PrivateKey()
    let serverTime = Date(timeIntervalSince1970: 1_900_000_000)

    var keySet: OfflineGrantKeySet {
        let representation = privateKey.publicKey.x963Representation
        return OfflineGrantKeySet(keys: [OfflineGrantVerificationKey(
            kid: "synthetic-kid",
            kty: "EC",
            crv: "P-256",
            x: Self.base64URL(representation.subdata(in: 1..<33)),
            y: Self.base64URL(representation.subdata(in: 33..<65)),
            alg: "ES256",
            use: "sig"
        )])
    }

    var publicJWK: OfflinePublicJWK {
        let key = keySet.keys[0]
        return OfflinePublicJWK(kty: key.kty, crv: key.crv, x: key.x, y: key.y)
    }

    func receipt(
        scope: OfflineSnapshotScope,
        clock: any OfflineMonotonicClock,
        authVersion: Int = 1
    ) throws -> OfflineGrantReceipt {
        try OfflineGrantVerifier(clock: clock).verifyOnline(
            compactGrant(for: scope, authVersion: authVersion),
            keySet: keySet,
            expectedScope: scope,
            backendIssuedAt: serverTime
        )
    }

    func compactGrant(
        for scope: OfflineSnapshotScope,
        issuedAt: Date? = nil,
        authVersion: Int = 1
    ) throws -> String {
        let now = Int64((issuedAt ?? serverTime).timeIntervalSince1970)
        let header: [String: Any] = ["alg": "ES256", "kid": "synthetic-kid", "typ": "lumino-offline-grant+jwt"]
        let module: [String: Any] = ["module": scope.module.rawValue, "methods": ["GET"], "filters": scope.filters]
        let claims: [String: Any] = [
            "iss": "lumino-backend", "aud": "lumino-mobile-offline", "v": 1,
            "jti": UUID().uuidString.lowercased(), "iat": now, "nbf": now, "exp": now + 8 * 60 * 60,
            "sub": scope.userID, "sid": scope.sessionID, "cnf": ["jkt": scope.deviceThumbprint],
            "schoolId": scope.institutionID, "role": scope.role, "studentId": scope.studentID,
            "authVersion": authVersion, "contextRevision": scope.contextRevision, "modules": [module],
            "scope": "READ_ONLY_LOCAL"
        ]
        let encodedHeader = Self.base64URL(try JSONSerialization.data(withJSONObject: header, options: [.sortedKeys]))
        let encodedClaims = Self.base64URL(try JSONSerialization.data(withJSONObject: claims, options: [.sortedKeys]))
        let input = Data("\(encodedHeader).\(encodedClaims)".utf8)
        let signature = try privateKey.signature(for: input).rawRepresentation
        return "\(encodedHeader).\(encodedClaims).\(Self.base64URL(signature))"
    }

    private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
}

private enum SecureRandom {
    static func bytes(count: Int) throws -> Data {
        var data = Data(count: count)
        let status = data.withUnsafeMutableBytes { buffer in
            SecRandomCopyBytes(kSecRandomDefault, count, buffer.baseAddress!)
        }
        guard status == errSecSuccess else { throw OfflinePersistenceError.cryptographicFailure }
        return data
    }
}
