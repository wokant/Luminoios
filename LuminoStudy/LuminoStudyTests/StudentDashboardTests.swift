import Foundation
import Testing
@testable import LuminoStudy

@Suite(.serialized)
struct StudentDashboardTests {
    private static var liveBackendContextConfigured: Bool {
        let environment = ProcessInfo.processInfo.environment
        return [
            "LUMINO_MOBILE_TEST_BASE_URL",
            "LUMINO_MOBILE_TEST_EMAIL",
            "LUMINO_MOBILE_TEST_PASSWORD",
            "LUMINO_MOBILE_TEST_GUARDIAN_EMAIL",
            "LUMINO_MOBILE_TEST_SCHOOL_ID",
            "LUMINO_MOBILE_TEST_OTHER_SCHOOL_ID",
            "LUMINO_MOBILE_TEST_STUDENT_ID",
        ].allSatisfy { environment[$0]?.isEmpty == false }
    }

    @Test
    func requestUsesCurrentBearerAndInstitutionAndMapsEmptyEnrollment() async throws {
        DashboardStubURLProtocol.setResponse(statusCode: 200, body: Self.emptyDashboardJSON)
        let repository = try makeRepository()

        let dashboard = try await repository.load(
            context: StudentDashboardContext(schoolId: "synthetic-school", academicYearId: "synthetic-year")
        )

        #expect(dashboard.student.firstName == "Synthetic")
        #expect(dashboard.student.schoolName == "Synthetic School")
        #expect(dashboard.enrollments.isEmpty)
        let request = try #require(DashboardStubURLProtocol.lastRequest())
        #expect(request.url?.path == "/api/v1/student-portal/dashboard")
        #expect(request.url?.query == "academicYearId=synthetic-year")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer synthetic-access-token")
        #expect(request.value(forHTTPHeaderField: "X-School-Id") == "synthetic-school")
    }

    @Test
    func mapsInstitutionDenialWithoutExposingResponseBody() async throws {
        DashboardStubURLProtocol.setResponse(
            statusCode: 403,
            body: #"{"statusCode":403,"message":"Synthetic forbidden detail","path":"/student-portal/dashboard","timestamp":"2026-11-30T00:00:00Z"}"#
        )
        let repository = try makeRepository()

        do {
            _ = try await repository.load(context: StudentDashboardContext(schoolId: "synthetic-school", academicYearId: nil))
            Issue.record("Expected a denied institution context")
        } catch let failure as StudentDashboardFailure {
            #expect(failure == .institutionAccessDenied)
        }
    }

    @Test
    func expiredDashboardRequestRefreshesOnceAndRetriesWithRotatedBearer() async throws {
        DashboardStubURLProtocol.setResponses([
            (401, #"{"statusCode":401,"message":"Unauthorized"}"#),
            (200, Self.emptyDashboardJSON),
        ])
        let authentication = RotatingDashboardAuthenticationRepository()
        let repository = try makeRepository(authenticationRepository: authentication)

        let result = try await repository.load(context: StudentDashboardContext(schoolId: "synthetic-school", academicYearId: nil))

        #expect(result.student.firstName == "Synthetic")
        #expect(await authentication.refreshCount() == 1)
        #expect(await authentication.invalidatedTokens().isEmpty)
        let requests = DashboardStubURLProtocol.capturedRequests()
        #expect(requests.count == 2)
        #expect(requests[0].value(forHTTPHeaderField: "Authorization") == "Bearer synthetic-expired-access-token")
        #expect(requests[1].value(forHTTPHeaderField: "Authorization") == "Bearer synthetic-refreshed-access-token")
    }

    @Test
    func forbiddenAcademicRequestDoesNotRefresh() async throws {
        DashboardStubURLProtocol.setResponse(statusCode: 403, body: #"{"statusCode":403}"#)
        let authentication = RotatingDashboardAuthenticationRepository()
        let repository = try makeRepository(authenticationRepository: authentication)

        do {
            _ = try await repository.load(context: StudentDashboardContext(schoolId: "synthetic-school", academicYearId: nil))
            Issue.record("Expected institution authorization to fail")
        } catch let failure as StudentDashboardFailure {
            #expect(failure == .institutionAccessDenied)
        }
        #expect(await authentication.refreshCount() == 0)
        #expect(DashboardStubURLProtocol.capturedRequests().count == 1)
    }

    @Test
    func retryUnauthorizedInvalidatesOnlyTheStillCurrentSession() async throws {
        DashboardStubURLProtocol.setResponses([
            (401, #"{"statusCode":401}"#),
            (401, #"{"statusCode":401}"#),
        ])
        let authentication = RotatingDashboardAuthenticationRepository()
        let repository = try makeRepository(authenticationRepository: authentication)

        do {
            _ = try await repository.load(context: StudentDashboardContext(schoolId: "synthetic-school", academicYearId: nil))
            Issue.record("Expected the single retry to remain unauthorized")
        } catch let failure as StudentDashboardFailure {
            #expect(failure == .unauthorized)
        }

        #expect(await authentication.refreshCount() == 1)
        #expect(await authentication.invalidatedTokens() == ["synthetic-refreshed-access-token"])
        #expect(DashboardStubURLProtocol.capturedRequests().count == 2)
    }

    @Test
    func transientRefreshErrorRemainsRetryableInsteadOfBecomingUnauthorized() async throws {
        DashboardStubURLProtocol.setResponse(statusCode: 401, body: #"{"statusCode":401}"#)
        let authentication = RotatingDashboardAuthenticationRepository(refreshError: .networkUnavailable)
        let repository = try makeRepository(authenticationRepository: authentication)

        do {
            _ = try await repository.load(context: StudentDashboardContext(schoolId: "synthetic-school", academicYearId: nil))
            Issue.record("Expected transient refresh failure")
        } catch let failure as StudentDashboardFailure {
            #expect(failure == .networkUnavailable)
        }

        #expect(await authentication.refreshCount() == 1)
        #expect(await authentication.invalidatedTokens().isEmpty)
        #expect(DashboardStubURLProtocol.capturedRequests().count == 1)
    }

    @Test
    func failedSecureInvalidationIsNotFlattenedToUnauthorized() async throws {
        DashboardStubURLProtocol.setResponses([
            (401, #"{"statusCode":401}"#),
            (401, #"{"statusCode":401}"#),
        ])
        let authentication = RotatingDashboardAuthenticationRepository(invalidationError: .secureStorage)
        let repository = try makeRepository(authenticationRepository: authentication)

        do {
            _ = try await repository.load(context: StudentDashboardContext(schoolId: "synthetic-school", academicYearId: nil))
            Issue.record("Expected secure storage failure to propagate")
        } catch let failure as StudentDashboardFailure {
            #expect(failure == .secureStorage)
        }

        #expect(await authentication.refreshCount() == 1)
        #expect(await authentication.invalidatedTokens() == ["synthetic-refreshed-access-token"])
    }

    @Test @MainActor
    func unauthorizedScheduleRequestClearsAcademicStatesAndSignalsSessionExpiry() async {
        let viewModel = StudentAcademicViewModels(repository: UnauthorizedScheduleDashboardRepository())

        await viewModel.schedule.load(context: StudentDashboardContext(schoolId: "synthetic-school", academicYearId: nil))

        #expect(viewModel.sessionExpired)
        #expect(viewModel.dashboard.state == .idle)
        #expect(viewModel.subjects.state == .idle)
        #expect(viewModel.subjects.detailState == .idle)
        #expect(viewModel.schedule.state == .idle)
        #expect(viewModel.grades.state == .idle)
        #expect(viewModel.attendance.state == .idle)
    }

    @Test @MainActor
    func authorizationAndStorageFailuresHidePreviouslyLoadedSchedule() async {
        let context = StudentDashboardContext(schoolId: "synthetic-school", academicYearId: nil)
        let visibleSchedule = [StudentDashboardScheduleEntry(
            dayOfWeek: 1,
            startsAt: "08:00",
            endsAt: "09:00",
            room: "Synthetic Room 9A",
            classroomName: "Synthetic 9A",
            subjectName: "Synthetic Mathematics",
            teacherFirstName: "Synthetic",
            teacherLastName: "Teacher"
        )]

        for failure in [StudentDashboardFailure.unauthorized, .institutionAccessDenied, .secureStorage] {
            let repository = SequentialScheduleDashboardRepository(results: [
                .success(visibleSchedule),
                .failure(failure),
            ])
            let viewModel = StudentAcademicViewModels(repository: repository)

            await viewModel.schedule.load(context: context)
            #expect(viewModel.schedule.state == .success(visibleSchedule))

            await viewModel.schedule.load(context: context)

            if failure == .institutionAccessDenied {
                #expect(viewModel.schedule.state == .failure(.institutionAccessDenied))
            } else {
                #expect(viewModel.schedule.state == .idle)
            }
            if failure == .unauthorized {
                #expect(viewModel.sessionExpired)
            }
            if failure == .secureStorage {
                #expect(viewModel.dashboard.state == .failure(.secureStorage))
            }
        }
    }

    @Test
    func subjectDetailUsesAuthenticatedSchoolContextAndMapsPublishedAcademicData() async throws {
        DashboardStubURLProtocol.setResponse(statusCode: 200, body: Self.subjectDetailJSON)
        let repository = try makeRepository()

        let detail = try await repository.loadSubjectDetail(
            context: StudentDashboardContext(schoolId: "synthetic-school", academicYearId: nil),
            assignmentId: "synthetic-assignment"
        )

        #expect(detail.name == "Synthetic Mathematics")
        #expect(detail.classroomName == "Synthetic 9A")
        #expect(detail.teacherFirstName == "Synthetic")
        #expect(detail.schedule.count == 1)
        #expect(detail.publishedTasks.map(\.title) == ["Synthetic workbook"])
        let request = try #require(DashboardStubURLProtocol.lastRequest())
        #expect(request.url?.path == "/api/v1/student-portal/subjects/synthetic-assignment")
        #expect(request.url?.query == nil)
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer synthetic-access-token")
        #expect(request.value(forHTTPHeaderField: "X-School-Id") == "synthetic-school")
    }

    @Test
    func subjectListUsesDedicatedAuthenticatedEndpoint() async throws {
        DashboardStubURLProtocol.setResponse(statusCode: 200, body: Self.subjectsJSON)
        let repository = try makeRepository()

        let subjects = try await repository.loadSubjects(
            context: StudentDashboardContext(schoolId: "synthetic-school", academicYearId: nil)
        )

        #expect(subjects.map(\.assignmentId) == ["synthetic-assignment"])
        #expect(subjects.map(\.name) == ["Synthetic Mathematics"])
        let request = try #require(DashboardStubURLProtocol.lastRequest())
        #expect(request.url?.path == "/api/v1/student-portal/subjects")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer synthetic-access-token")
        #expect(request.value(forHTTPHeaderField: "X-School-Id") == "synthetic-school")
    }

    @Test
    func scheduleUsesAuthenticatedStudentEndpointAndInstitutionContext() async throws {
        DashboardStubURLProtocol.setResponse(statusCode: 200, body: Self.scheduleJSON)
        let repository = try makeRepository()

        let entries = try await repository.loadSchedule(
            context: StudentDashboardContext(schoolId: "synthetic-school", academicYearId: "synthetic-year")
        )

        #expect(entries.count == 1)
        #expect(entries[0].subjectName == "Synthetic Mathematics")
        #expect(entries[0].teacherFirstName == "Synthetic")
        #expect(entries[0].room == "Synthetic Room 9A")
        let request = try #require(DashboardStubURLProtocol.lastRequest())
        #expect(request.url?.path == "/api/v1/student-portal/schedule")
        #expect(request.url?.query == "academicYearId=synthetic-year")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer synthetic-access-token")
        #expect(request.value(forHTTPHeaderField: "X-School-Id") == "synthetic-school")
    }

    @Test @MainActor
    func gradesUsesMobileSessionSchoolAndDocumentedPeriodFilters() async throws {
        DashboardStubURLProtocol.setResponse(statusCode: 200, body: Self.gradesJSON)
        let repository = try makeRepository()
        let context = StudentDashboardContext(schoolId: "synthetic-school", academicYearId: "synthetic-year")
        let viewModel = StudentAcademicViewModels(repository: repository)
        await viewModel.grades.load(context: context, academicPeriodId: "synthetic-period")
        guard case .success(let grades) = viewModel.grades.state else {
            Issue.record("Expected grades to load through the student ViewModel")
            return
        }

        #expect(grades.hasActiveEnrollment)
        #expect(grades.academicYearName == "Synthetic 2026")
        #expect(grades.items.map(\.assessmentName) == ["Synthetic exam"])
        #expect(grades.items.first?.score == "4.2")
        #expect(grades.items.first?.comment == "Synthetic pedagogical feedback for the student.")
        #expect(grades.items.first?.maxScore == "5.0")
        #expect(grades.items.first?.classroomName == "Synthetic 9A")
        #expect(grades.periods.map(\.id) == ["synthetic-period"])
        let request = try #require(DashboardStubURLProtocol.lastRequest())
        #expect(request.url?.path == "/api/v1/student-portal/grades")
        #expect(request.url?.query == "academicYearId=synthetic-year&academicPeriodId=synthetic-period")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer synthetic-access-token")
        #expect(request.value(forHTTPHeaderField: "X-School-Id") == "synthetic-school")
    }

    @Test @MainActor
    func attendanceUsesMobileSessionAndMapsAuthorizedFields() async throws {
        DashboardStubURLProtocol.setResponse(statusCode: 200, body: Self.attendanceJSON)
        let repository = try makeRepository()
        let context = StudentDashboardContext(schoolId: "synthetic-school", academicYearId: "synthetic-year")
        let viewModel = StudentAcademicViewModels(repository: repository)
        await viewModel.attendance.load(
            context: context,
            filters: StudentAttendanceFilters(
                from: "2026-03-01T00:00:00Z",
                to: "2026-03-31T23:59:59Z",
                academicPeriodId: "synthetic-period",
                subjectId: "synthetic-subject",
                status: "ABSENT"
            )
        )
        guard case .success(let attendance) = viewModel.attendance.state else {
            Issue.record("Expected attendance to load through the student ViewModel")
            return
        }

        #expect(attendance.hasActiveEnrollment)
        #expect(attendance.items.map(\.status) == ["ABSENT"])
        #expect(attendance.items.first?.subjectName == "Synthetic Mathematics")
        #expect(attendance.items.first?.teacherName == "Synthetic Teacher")
        #expect(attendance.items.first?.note == "Synthetic note")
        #expect(attendance.summary.absent == 1)
        #expect(attendance.summary.attendancePercentage == 75)
        let request = try #require(DashboardStubURLProtocol.lastRequest())
        #expect(request.url?.path == "/api/v1/student-portal/attendance")
        let queryItems = URLComponents(url: try #require(request.url), resolvingAgainstBaseURL: false)?.queryItems ?? []
        #expect(Dictionary(uniqueKeysWithValues: queryItems.compactMap { item in item.value.map { (item.name, $0) } }) == [
            "academicYearId": "synthetic-year",
            "from": "2026-03-01T00:00:00Z",
            "to": "2026-03-31T23:59:59Z",
            "academicPeriodId": "synthetic-period",
            "subjectId": "synthetic-subject",
            "status": "ABSENT"
        ])
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer synthetic-access-token")
        #expect(request.value(forHTTPHeaderField: "X-School-Id") == "synthetic-school")
    }

    @Test @MainActor
    func attendancePresentationRetainsVisibleFilterAndClearsItForNewContext() {
        let attendance = Self.presentationAttendance
        let firstContext = UUID()
        var presentation = StudentAttendancePresentationState()
        presentation.activate(contextGeneration: firstContext)
        presentation.selectedPeriodId = "synthetic-attendance-period"
        presentation.retainLoadedAttendance(from: .success(attendance))

        #expect(presentation.retainedAttendance == attendance)
        #expect(presentation.selectedPeriodId == "synthetic-attendance-period")

        presentation.activate(contextGeneration: UUID())
        #expect(presentation.selectedPeriodId.isEmpty)
        #expect(presentation.retainedAttendance == nil)
    }

    @Test @MainActor
    func lateAttendanceResponseCannotRestoreThePreviousContext() async {
        let repository = DeferredAttendanceRepository()
        let viewModel = StudentAcademicViewModels(repository: repository)
        let firstContext = StudentDashboardContext(schoolId: "synthetic-school-a", academicYearId: nil)
        let secondContext = StudentDashboardContext(schoolId: "synthetic-school-b", academicYearId: nil)

        let firstRequest = Task { await viewModel.attendance.load(context: firstContext) }
        await repository.waitUntilRequested(schoolID: firstContext.schoolId)
        viewModel.clear()
        let secondRequest = Task { await viewModel.attendance.load(context: secondContext) }
        await repository.waitUntilRequested(schoolID: secondContext.schoolId)

        let secondAttendance = Self.presentationAttendance
        let staleAttendance = StudentAttendance(
            hasActiveEnrollment: true,
            academicYearName: "Stale Context Year",
            periods: [],
            items: [StudentAttendanceItem(
                id: "stale-context-record",
                attendanceDate: "2026-11-30T00:00:00Z",
                status: "PRESENT",
                note: nil,
                subjectName: "Stale Context Mathematics",
                teacherName: "Stale Context Teacher"
            )],
            summary: StudentAttendanceSummary(total: 1, present: 1, absent: 0, late: 0, justified: 0, attendancePercentage: 100)
        )
        await repository.complete(secondAttendance, schoolID: secondContext.schoolId)
        await secondRequest.value
        await repository.complete(staleAttendance, schoolID: firstContext.schoolId)
        await firstRequest.value

        #expect(viewModel.attendance.state == .success(secondAttendance))
    }

    @Test @MainActor
    func academicViewModelsRepresentEmptyFailureAndClearedStates() async {
        let emptyGrades = StudentGrades(hasActiveEnrollment: false, academicYearName: nil, periods: [], items: [], summaries: [])
        let repository = StaticAcademicDashboardRepository(
            grades: .success(emptyGrades),
            attendance: .failure(.networkUnavailable)
        )
        let viewModel = StudentAcademicViewModels(repository: repository)
        let context = StudentDashboardContext(schoolId: "synthetic-school", academicYearId: nil)

        await viewModel.grades.load(context: context)
        #expect(viewModel.grades.state == .empty(emptyGrades))

        await viewModel.attendance.load(context: context)
        #expect(viewModel.attendance.state == .failure(.networkUnavailable))

        viewModel.clear()
        #expect(viewModel.grades.state == .idle)
        #expect(viewModel.attendance.state == .idle)
    }

    @Test @MainActor
    func formatsSubjectWeekdaysAndDueDatesForSpanishAndEnglish() {
        let spanish = Locale(identifier: "es_CO")
        let english = Locale(identifier: "en_US")
        #expect(StudentDashboardFormatting.weekdayName(1, locale: spanish) == "lunes")
        #expect(StudentDashboardFormatting.weekdayName(1, locale: english) == "Monday")
        #expect(StudentDashboardFormatting.weekdayName(0, locale: english) == "Day unavailable")

        let dueAt = "2026-12-01T09:00:00-05:00"
        let spanishDate = StudentDashboardFormatting.dateOrDateTime(dueAt, locale: spanish)
        let englishDate = StudentDashboardFormatting.dateOrDateTime(dueAt, locale: english)
        #expect(spanishDate != dueAt)
        #expect(englishDate != dueAt)
        #expect(spanishDate.contains("2026"))
        #expect(englishDate.contains("2026"))
        #expect(spanishDate != englishDate)
        let spanishTime = StudentDashboardFormatting.timeOrDateTime("08:00:00", locale: spanish, includeDate: false)
        let englishTime = StudentDashboardFormatting.timeOrDateTime("08:00:00", locale: english, includeDate: false)
        #expect(spanishTime != "08:00:00")
        #expect(englishTime != "08:00:00")
        #expect(spanishTime != englishTime)
    }

    @Test @MainActor
    func formatsAttendanceCivilDateWithoutApplyingDeviceTimezone() throws {
        let rawDate = "2026-12-02T00:00:00.000Z"
        let spanish = Locale(identifier: "es_CO")
        let english = Locale(identifier: "en_US")

        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.timeZone = try #require(TimeZone(secondsFromGMT: 0))
        parser.dateFormat = "yyyy-MM-dd"
        parser.isLenient = false
        let utcMidnight = try #require(parser.date(from: "2026-12-02"))

        let spanishExpected = DateFormatter()
        spanishExpected.locale = spanish
        spanishExpected.timeZone = try #require(TimeZone(secondsFromGMT: 0))
        spanishExpected.dateStyle = .medium
        spanishExpected.timeStyle = .none

        let englishExpected = DateFormatter()
        englishExpected.locale = english
        englishExpected.timeZone = try #require(TimeZone(secondsFromGMT: 0))
        englishExpected.dateStyle = .medium
        englishExpected.timeStyle = .none

        let spanishDate = StudentDashboardFormatting.civilDate(rawDate, locale: spanish)
        let englishDate = StudentDashboardFormatting.civilDate(rawDate, locale: english)
        #expect(spanishDate == spanishExpected.string(from: utcMidnight))
        #expect(englishDate == englishExpected.string(from: utcMidnight))
        #expect(!spanishDate.contains(":") && !englishDate.contains(":"))
        #expect(StudentDashboardFormatting.civilDate("invalid-date", locale: english) == "invalid-date")
    }

    @Test
    @MainActor
    func scheduleTimesPreserveWallClockAcrossDeviceZonesAndWireOffsets() throws {
        let english = Locale(identifier: "en_US")
        let utcTime = "1970-01-01T13:00:00.000Z"
        let institutionOffsetTime = "2026-12-01T13:00:00-05:00"

        for identifier in ["America/Bogota", "Asia/Tokyo"] {
            let timeZone = try #require(TimeZone(identifier: identifier))
            let fromUTC = StudentDashboardFormatting.timeOrDateTime(
                utcTime, locale: english, includeDate: false, timeZone: timeZone
            )
            let fromInstitutionOffset = StudentDashboardFormatting.timeOrDateTime(
                institutionOffsetTime, locale: english, includeDate: false, timeZone: timeZone
            )

            #expect(fromUTC == fromInstitutionOffset)
            #expect(fromUTC.contains("1:00"))
        }
    }

    @Test
    func taskSubmissionDecodesOnlyDashboardStateAndTimestamp() throws {
        let json = Data(#"{"status":"SUBMITTED","submittedAt":"2026-12-01T00:00:00Z"}"#.utf8)
        let submission = try JSONDecoder().decode(ApiStudentTaskSubmissionDto.self, from: json)

        #expect(submission.status == "SUBMITTED")
        #expect(submission.submittedAt == "2026-12-01T00:00:00Z")
        #expect(!Mirror(reflecting: submission).children.contains { ["id", "content", "updatedAt", "grade"].contains($0.label) })
    }

    @Test @MainActor
    func viewModelDistinguishesEmptyDashboardAndSanitizedFailure() async {
        let empty = StudentDashboard(
            student: StudentDashboardProfile(firstName: "Synthetic", lastName: "Student", schoolName: "Synthetic School", isActive: true),
            enrollments: [], subjects: [], schedule: [], tasks: [], events: [], grades: [], gradeSummaries: []
        )
        let emptyViewModel = StudentAcademicViewModels(repository: StaticDashboardRepository(result: .success(empty)))
        await emptyViewModel.dashboard.load(context: StudentDashboardContext(schoolId: "synthetic-school", academicYearId: nil))
        #expect(emptyViewModel.dashboard.state == .empty(empty))

        let failedViewModel = StudentAcademicViewModels(repository: StaticDashboardRepository(result: .failure(.networkUnavailable)))
        await failedViewModel.dashboard.load(context: StudentDashboardContext(schoolId: "synthetic-school", academicYearId: nil))
        #expect(failedViewModel.dashboard.state == .failure(.networkUnavailable))
    }

    @Test @MainActor
    func viewModelClearRemovesPreviouslyLoadedDashboardState() async {
        let dashboard = StudentDashboard(
            student: StudentDashboardProfile(firstName: "Synthetic", lastName: "Student", schoolName: "Synthetic School", isActive: true),
            enrollments: [],
            subjects: [StudentDashboardSubject(
                assignmentId: "synthetic-assignment",
                name: "Synthetic Mathematics",
                code: "MAT",
                classroomName: "Synthetic 9A",
                teacherFirstName: "Synthetic",
                teacherLastName: "Teacher",
                academicYearName: "Synthetic 2026"
            )],
            schedule: [StudentDashboardScheduleEntry(
                dayOfWeek: 1,
                startsAt: "08:00",
                endsAt: "09:00",
                room: "Synthetic Room 9A",
                classroomName: "Synthetic 9A",
                subjectName: "Synthetic Mathematics",
                teacherFirstName: "Synthetic",
                teacherLastName: "Teacher"
            )],
            tasks: [], events: [], grades: [], gradeSummaries: []
        )
        let viewModel = StudentAcademicViewModels(repository: StaticDashboardRepository(result: .success(dashboard)))
        await viewModel.dashboard.load(context: StudentDashboardContext(schoolId: "synthetic-school", academicYearId: nil))
        #expect(viewModel.dashboard.state == .empty(dashboard))
        await viewModel.subjects.load(context: StudentDashboardContext(schoolId: "synthetic-school", academicYearId: nil))
        await viewModel.schedule.load(context: StudentDashboardContext(schoolId: "synthetic-school", academicYearId: nil))
        #expect(viewModel.subjects.state == .success(dashboard.subjects))
        #expect(viewModel.schedule.state == .success(dashboard.schedule))

        viewModel.clear()

        #expect(viewModel.dashboard.state == .idle)
        #expect(viewModel.subjects.state == .idle)
        #expect(viewModel.schedule.state == .idle)
        #expect(viewModel.grades.state == .idle)
        #expect(viewModel.attendance.state == .idle)
    }

    @Test @MainActor
    func clearCancelsOutstandingDashboardRequest() async {
        DashboardStubURLProtocol.holdNextResponseUntilCancelled()
        let viewModel = StudentAcademicViewModels(repository: try! makeRepository())
        let context = StudentDashboardContext(schoolId: "synthetic-school", academicYearId: nil)

        let loadTask = Task { await viewModel.dashboard.load(context: context) }
        let requestStarted = await DashboardStubURLProtocol.waitForRequestStart()

        #expect(requestStarted)
        viewModel.clear()

        let requestStopped = await DashboardStubURLProtocol.waitForRequestStop()
        #expect(requestStopped)
        await loadTask.value
        #expect(viewModel.dashboard.state == .idle)
    }

    @Test @MainActor
    func identicalSubjectsLoadsShareOneInFlightRequest() async {
        let repository = SingleFlightSubjectsRepository()
        let viewModel = StudentSubjectsViewModel(repository: repository, failureHandler: StudentAcademicFailureHandler())
        let context = StudentDashboardContext(schoolId: "synthetic-school", academicYearId: "synthetic-year")

        let firstLoad = Task { await viewModel.load(context: context) }
        await repository.waitUntilRequested()
        let duplicateLoad = Task { await viewModel.load(context: context) }

        #expect(await repository.requestCount() == 1)
        await repository.complete(with: [])
        await firstLoad.value
        await duplicateLoad.value
        #expect(viewModel.state == .empty)
        #expect(await repository.requestCount() == 1)
    }

    @Test @MainActor
    func reconnectForegroundAndManualRefreshesShareOneRequestPerAcademicModule() async {
        let repository = SingleFlightAcademicModulesRepository()
        let viewModel = StudentAcademicViewModels(repository: repository)
        let context = StudentDashboardContext(schoolId: "synthetic-school", academicYearId: "synthetic-year")
        let filters = StudentAttendanceFilters(academicPeriodId: "synthetic-period", subjectId: "synthetic-subject")

        let initialLoads = [
            Task { await viewModel.subjects.load(context: context) },
            Task { await viewModel.schedule.load(context: context) },
            Task { await viewModel.grades.load(context: context, academicPeriodId: "synthetic-period") },
            Task { await viewModel.attendance.load(context: context, filters: filters) },
        ]
        for module in ["subjects", "schedule", "grades", "attendance"] {
            await repository.waitUntilRequested(module)
        }

        // Model reconnect, foreground, and pull-to-refresh arriving together for each active view.
        var coalescedLoads: [Task<Void, Never>] = []
        for _ in 0..<3 {
            coalescedLoads += [
                Task { await viewModel.subjects.load(context: context) },
                Task { await viewModel.schedule.load(context: context) },
                Task { await viewModel.grades.load(context: context, academicPeriodId: "synthetic-period") },
                Task { await viewModel.attendance.load(context: context, filters: filters) },
            ]
            await Task.yield()
        }
        #expect(await repository.requestCounts() == ["subjects": 1, "schedule": 1, "grades": 1, "attendance": 1])

        await repository.completeSubjects([])
        await repository.completeSchedule([])
        await repository.completeGrades(StudentGrades(
            hasActiveEnrollment: true, academicYearName: "Synthetic 2026", periods: [], items: [], summaries: []
        ))
        await repository.completeAttendance(StudentAttendance(
            hasActiveEnrollment: true,
            academicYearName: "Synthetic 2026",
            periods: [],
            items: [],
            summary: StudentAttendanceSummary(total: 0, present: 0, absent: 0, late: 0, justified: 0, attendancePercentage: nil)
        ))
        for load in initialLoads + coalescedLoads { await load.value }

        #expect(viewModel.subjects.state == .empty)
        #expect(viewModel.schedule.state == .empty)
        #expect(viewModel.grades.state == .empty(StudentGrades(
            hasActiveEnrollment: true, academicYearName: "Synthetic 2026", periods: [], items: [], summaries: []
        )))
        #expect(viewModel.attendance.state == .empty(StudentAttendance(
            hasActiveEnrollment: true,
            academicYearName: "Synthetic 2026",
            periods: [],
            items: [],
            summary: StudentAttendanceSummary(total: 0, present: 0, absent: 0, late: 0, justified: 0, attendancePercentage: nil)
        )))
        #expect(await repository.requestCounts() == ["subjects": 1, "schedule": 1, "grades": 1, "attendance": 1])
    }

    @Test @MainActor
    func ignoresNonCooperativeDashboardResponseFromPreviousContext() async {
        let repository = NonCooperativeDashboardRepository()
        let viewModel = StudentAcademicViewModels(repository: repository)
        let oldContext = StudentDashboardContext(schoolId: "synthetic-old-school", academicYearId: nil)
        let newContext = StudentDashboardContext(schoolId: "synthetic-new-school", academicYearId: nil)
        let oldDashboard = Self.dashboard(schoolName: "Synthetic Old School")
        let newDashboard = Self.dashboard(schoolName: "Synthetic New School")

        let oldRequest = Task { await viewModel.dashboard.load(context: oldContext) }
        await repository.waitUntilRequested(schoolID: oldContext.schoolId)
        viewModel.clear()

        await repository.setImmediateResult(newDashboard, for: newContext.schoolId)
        await viewModel.dashboard.load(context: newContext)
        #expect(viewModel.dashboard.state == .empty(newDashboard))

        await repository.complete(oldDashboard, for: oldContext.schoolId)
        await oldRequest.value
        #expect(viewModel.dashboard.state == .empty(newDashboard))
    }

    private static func dashboard(schoolName: String) -> StudentDashboard {
        StudentDashboard(
            student: StudentDashboardProfile(firstName: "Synthetic", lastName: "Student", schoolName: schoolName, isActive: true),
            enrollments: [], subjects: [], schedule: [], tasks: [], events: [], grades: [], gradeSummaries: []
        )
    }

    @Test(.enabled(if: Self.liveBackendContextConfigured, "requires synthetic live backend context")) @MainActor
    func liveBackendResponseMapsThroughNetworkingRepositoryAndViewModel() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard let baseURLValue = environment["LUMINO_MOBILE_TEST_BASE_URL"],
              let email = environment["LUMINO_MOBILE_TEST_EMAIL"],
              let password = environment["LUMINO_MOBILE_TEST_PASSWORD"],
              let guardianEmail = environment["LUMINO_MOBILE_TEST_GUARDIAN_EMAIL"],
              let schoolId = environment["LUMINO_MOBILE_TEST_SCHOOL_ID"],
              let otherSchoolId = environment["LUMINO_MOBILE_TEST_OTHER_SCHOOL_ID"],
              let studentId = environment["LUMINO_MOBILE_TEST_STUDENT_ID"] else {
            Issue.record("Synthetic live backend credentials and identifiers were not available")
            return
        }
        let liveContext = DashboardLiveIntegrationContext(
            baseUrl: baseURLValue,
            email: email,
            password: password,
            guardianEmail: guardianEmail,
            schoolId: schoolId,
            otherSchoolId: otherSchoolId,
            studentId: studentId
        )
        guard let baseURL = URL(string: liveContext.baseUrl),
              baseURL.host == "127.0.0.1" else {
            Issue.record("Live backend context must use the runner's loopback-only backend URL")
            return
        }

        let configuration = try APIConfiguration(environment: .development, baseURL: baseURL)
        let accessToken = try await Self.mobileAccessToken(
            baseURL: baseURL,
            email: liveContext.email,
            password: liveContext.password
        )
        let repository = StudentDashboardRemoteRepository(
            httpClient: URLSessionHTTPClient(configuration: configuration),
            authenticationRepository: DashboardLiveAuthenticationRepository(accessToken: accessToken)
        )
        let viewModel = StudentAcademicViewModels(repository: repository)

        await viewModel.dashboard.load(context: StudentDashboardContext(schoolId: liveContext.schoolId, academicYearId: nil))

        guard case .success(let dashboard) = viewModel.dashboard.state else {
            Issue.record("Expected the live synthetic dashboard response to load successfully")
            return
        }
        let liveDashboardData = try await Self.liveResponseData(
            baseURL: baseURL,
            path: "student-portal/dashboard",
            accessToken: accessToken,
            schoolId: liveContext.schoolId
        )
        #expect(!String(decoding: liveDashboardData, as: UTF8.self).contains(Self.pedagogicalFeedback))
        #expect(dashboard.student.firstName == "Synthetic")
        #expect(dashboard.student.lastName == "Mobile Student")
        #expect(dashboard.enrollments.map(\.academicYearName) == ["Synthetic School Year 2026"])
        #expect(dashboard.enrollments.map(\.classroomName) == ["Synthetic Mobile 9A"])
        #expect(dashboard.subjects.map(\.name) == ["Synthetic Mobile Mathematics"])
        #expect(dashboard.schedule.map(\.room) == ["Synthetic Mobile Room 9A"])
        #expect(dashboard.tasks.map(\.title) == ["Synthetic Mobile Workbook Task"])
        #expect(dashboard.events.map(\.title) == ["Synthetic Mobile Science Fair"])
        #expect(!dashboard.gradeSummaries.isEmpty)

        await viewModel.subjects.load(context: StudentDashboardContext(schoolId: liveContext.schoolId, academicYearId: nil))
        guard case .success(let subjects) = viewModel.subjects.state else {
            if case .failure(let failure) = viewModel.subjects.state {
                Issue.record("Expected live synthetic subjects to load; mapped failure category: \(String(describing: failure))")
            } else {
                Issue.record("Expected live synthetic subjects to load; view state: \(String(describing: viewModel.subjects.state))")
            }
            return
        }
        #expect(subjects.map(\.name) == ["Synthetic Mobile Mathematics"])
        let assignmentId = try #require(subjects.first?.assignmentId)

        await viewModel.subjects.loadDetail(
            context: StudentDashboardContext(schoolId: liveContext.schoolId, academicYearId: nil),
            assignmentId: assignmentId
        )
        guard case .success(let subjectDetail) = viewModel.subjects.detailState else {
            Issue.record("Expected the live synthetic subject detail endpoint to load successfully")
            return
        }
        #expect(subjectDetail.name == "Synthetic Mobile Mathematics")
        #expect(subjectDetail.schedule.contains { $0.room == "Synthetic Mobile Room 9A" })

        await viewModel.schedule.load(context: StudentDashboardContext(schoolId: liveContext.schoolId, academicYearId: nil))
        guard case .success(let schedule) = viewModel.schedule.state else {
            Issue.record("Expected the live synthetic schedule endpoint to load successfully")
            return
        }
        #expect(schedule.contains { $0.room == "Synthetic Mobile Room 9A" && $0.subjectName == "Synthetic Mobile Mathematics" })

        let periodId = dashboard.gradeSummaries.first?.periodId
        await viewModel.grades.load(
            context: StudentDashboardContext(schoolId: liveContext.schoolId, academicYearId: nil),
            academicPeriodId: periodId
        )
        guard case .success(let grades) = viewModel.grades.state else {
            Issue.record("Expected the live synthetic grades endpoint to load successfully")
            return
        }
        #expect(grades.items.contains { $0.assessmentName == "Synthetic Mobile Quiz 1" && $0.score == "4.5" })
        let liveGradesData = try await Self.liveResponseData(
            baseURL: baseURL,
            path: "student-portal/grades",
            accessToken: accessToken,
            schoolId: liveContext.schoolId
        )
        let gradesPayload = try #require(JSONSerialization.jsonObject(with: liveGradesData) as? [String: Any])
        let gradeItems = try #require(gradesPayload["items"] as? [[String: Any]])
        let feedback = gradeItems.first {
            (($0["assessment"] as? [String: Any])?["name"] as? String) == "Synthetic Mobile Quiz 1"
        }?["comment"] as? String
        #expect(feedback == Self.pedagogicalFeedback)

        let guardianToken = try await Self.mobileAccessToken(
            baseURL: baseURL,
            email: liveContext.guardianEmail,
            password: liveContext.password
        )
        let guardianGradesData = try await Self.liveResponseData(
            baseURL: baseURL,
            path: "guardian-portal/children/\(liveContext.studentId)/grades",
            accessToken: guardianToken,
            schoolId: liveContext.schoolId
        )
        let guardianGrades = try #require(JSONSerialization.jsonObject(with: guardianGradesData) as? [String: Any])
        let guardianGradeItems = try #require(guardianGrades["items"] as? [[String: Any]])
        let guardianFeedback = guardianGradeItems.first {
            (($0["assessment"] as? [String: Any])?["name"] as? String) == "Synthetic Mobile Quiz 1"
        }?["comment"] as? String
        #expect(guardianFeedback == Self.pedagogicalFeedback)

        await viewModel.attendance.load(context: StudentDashboardContext(schoolId: liveContext.schoolId, academicYearId: nil))
        guard case .success(let attendance) = viewModel.attendance.state else {
            Issue.record("Expected the live synthetic attendance endpoint to load successfully")
            return
        }
        #expect(attendance.items.contains { $0.status == "ABSENT" && $0.subjectName == "Synthetic Mobile Mathematics" })

        await viewModel.dashboard.load(context: StudentDashboardContext(schoolId: liveContext.otherSchoolId, academicYearId: nil))
        #expect(viewModel.dashboard.state == .failure(.institutionAccessDenied))

        viewModel.clear()
        #expect(viewModel.dashboard.state == .idle)
        #expect(viewModel.subjects.state == .idle)
        #expect(viewModel.subjects.detailState == .idle)
        #expect(viewModel.schedule.state == .idle)
        #expect(viewModel.grades.state == .idle)
        #expect(viewModel.attendance.state == .idle)
    }

    private func makeRepository() throws -> StudentDashboardRemoteRepository {
        try makeRepository(authenticationRepository: StaticDashboardAuthenticationRepository())
    }

    private func makeRepository(authenticationRepository: any AuthenticationRepository) throws -> StudentDashboardRemoteRepository {
        let configuration = try APIConfiguration(
            environment: .development,
            baseURL: URL(string: "http://127.0.0.1:43210/api/v1")!
        )
        let sessionConfiguration = URLSessionConfiguration.ephemeral
        sessionConfiguration.protocolClasses = [DashboardStubURLProtocol.self]
        let client = URLSessionHTTPClient(configuration: configuration, session: URLSession(configuration: sessionConfiguration))
        return StudentDashboardRemoteRepository(
            httpClient: client,
            authenticationRepository: authenticationRepository
        )
    }

    private static func mobileAccessToken(baseURL: URL, email: String, password: String) async throws -> String {
        var request = URLRequest(url: baseURL.appendingPathComponent("auth/mobile/login"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(DashboardLiveMobileLoginRequest(email: email, password: password))
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw StudentDashboardFailure.server
        }
        let login = try JSONDecoder().decode(DashboardLiveMobileLoginResponse.self, from: data)
        guard login.sessionScope == "MOBILE" else { throw StudentDashboardFailure.server }
        return login.accessToken
    }

    private static func liveResponseData(baseURL: URL, path: String, accessToken: String, schoolId: String) async throws -> Data {
        let endpointURL = path.split(separator: "/").reduce(baseURL) { url, component in
            url.appendingPathComponent(String(component))
        }
        var request = URLRequest(url: endpointURL)
        request.httpMethod = "GET"
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue(schoolId, forHTTPHeaderField: "X-School-Id")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw StudentDashboardFailure.server
        }
        return data
    }

    private static let pedagogicalFeedback = "Synthetic pedagogical feedback for the mobile student."

    private static let emptyDashboardJSON = #"""
    {
      "student": {
        "firstName": "Synthetic",
        "lastName": "Student",
        "isActive": true,
        "school": { "name": "Synthetic School" }
      },
      "enrollments": [],
      "subjects": [],
      "schedule": [],
      "tasks": [],
      "events": [],
      "grades": [],
      "summary": []
    }
    """#

    private static let subjectDetailJSON = #"""
    {
      "id": "synthetic-assignment",
      "subject": { "id": "synthetic-subject", "name": "Synthetic Mathematics", "code": "MAT" },
      "classroom": { "id": "synthetic-classroom", "name": "Synthetic 9A", "gradeLevel": "9" },
      "academicYear": { "id": "synthetic-year", "name": "Synthetic 2026", "startsOn": "2026-01-01", "endsOn": "2026-12-31", "isCurrent": true },
      "teacher": { "firstName": "Synthetic", "lastName": "Teacher" },
      "scheduleEntries": [{ "id": "synthetic-schedule", "dayOfWeek": 1, "startsAt": "08:00", "endsAt": "09:00", "room": "Room 9A" }],
      "tasks": [{ "id": "synthetic-task", "title": "Synthetic workbook", "dueAt": null, "maxScore": "5.0", "status": "PUBLISHED" }]
    }
    """#

    private static let subjectsJSON = #"""
    [{
      "id": "synthetic-subject", "name": "Synthetic Mathematics", "code": "MAT", "assignmentId": "synthetic-assignment",
      "classroom": { "id": "synthetic-classroom", "name": "Synthetic 9A", "gradeLevel": "9", "teachingAssignments": [] },
      "classroomId": "synthetic-classroom",
      "teacher": { "firstName": "Synthetic", "lastName": "Teacher" },
      "academicYear": { "id": "synthetic-year", "name": "Synthetic 2026", "startsOn": "2026-01-01", "endsOn": "2026-12-31", "isCurrent": true }
    }]
    """#

    private static let scheduleJSON = #"""
    [{
      "id": "synthetic-schedule", "dayOfWeek": 1, "startsAt": "08:00", "endsAt": "09:00", "room": "Synthetic Room 9A",
      "classroom": { "id": "synthetic-classroom", "name": "Synthetic 9A" },
      "teachingAssignment": {
        "id": "synthetic-assignment",
        "subject": { "id": "synthetic-subject", "name": "Synthetic Mathematics" },
        "teacher": { "user": { "firstName": "Synthetic", "lastName": "Teacher" } }
      }
    }]
    """#

    private static let gradesJSON = #"""
    {
      "enrollment": { "id": "synthetic-enrollment", "academicYear": { "id": "synthetic-year", "name": "Synthetic 2026" }, "classroom": { "id": "synthetic-classroom", "name": "Synthetic 9A", "gradeLevel": "9" } },
      "academicYear": { "id": "synthetic-year", "name": "Synthetic 2026" },
      "periods": [{ "id": "synthetic-period", "name": "Synthetic Period 1", "startsOn": "2026-01-01T00:00:00Z", "endsOn": "2026-04-30T23:59:59Z", "isClosed": false }],
      "items": [{ "id": "synthetic-grade", "score": "4.2", "comment": "Synthetic pedagogical feedback for the student.", "enrollment": { "id": "synthetic-enrollment", "academicYear": { "id": "synthetic-year", "name": "Synthetic 2026" }, "classroom": { "id": "synthetic-classroom", "name": "Synthetic 9A" } }, "assessment": { "id": "synthetic-assessment", "name": "Synthetic exam", "createdAt": "2026-03-01T12:00:00Z", "weight": "20", "maxScore": "5.0", "academicPeriod": { "id": "synthetic-period", "name": "Synthetic Period 1" }, "teachingAssignment": { "id": "synthetic-assignment", "subject": { "id": "synthetic-subject", "name": "Synthetic Mathematics", "code": "MAT" }, "classroom": { "id": "synthetic-classroom", "name": "Synthetic 9A" }, "teacher": { "user": { "firstName": "Synthetic", "lastName": "Teacher" } } } } }],
      "summary": [{ "periodId": "synthetic-period", "period": "Synthetic Period 1", "weightedAverage": "4.2" }]
    }
    """#

    private static let attendanceJSON = #"""
    {
      "enrollment": { "id": "synthetic-enrollment", "academicYear": { "id": "synthetic-year", "name": "Synthetic 2026" }, "classroom": { "id": "synthetic-classroom", "name": "Synthetic 9A", "gradeLevel": "9" } },
      "academicYear": { "id": "synthetic-year", "name": "Synthetic 2026" },
      "periods": [{ "id": "synthetic-period", "name": "Synthetic Period 1", "startsOn": "2026-01-01T00:00:00Z", "endsOn": "2026-04-30T23:59:59Z", "isClosed": false }],
      "items": [{ "id": "synthetic-attendance", "attendanceDate": "2026-03-02T08:00:00Z", "status": "ABSENT", "note": "Synthetic note", "teachingAssignment": { "id": "synthetic-assignment", "subject": { "id": "synthetic-subject", "name": "Synthetic Mathematics", "code": "MAT" }, "teacher": { "user": { "firstName": "Synthetic", "lastName": "Teacher" } } } }],
      "summary": { "total": 4, "present": 3, "absent": 1, "late": 0, "justified": 0, "attendancePercentage": 75 }
    }
    """#

    private static let presentationAttendance = StudentAttendance(
        hasActiveEnrollment: true,
        academicYearName: "Synthetic School Year 2026",
        periods: [StudentAcademicPeriod(
            id: "synthetic-attendance-period",
            name: "Synthetic Attendance Period 1",
            startsOn: "2026-08-01",
            endsOn: "2026-12-20",
            isClosed: false
        )],
        items: [StudentAttendanceItem(
            id: "synthetic-attendance-record",
            attendanceDate: "2026-12-02T00:00:00Z",
            status: "ABSENT",
            note: "Synthetic attendance note.",
            subjectName: "Synthetic Attendance Mathematics",
            teacherName: "Synthetic Attendance Teacher"
        )],
        summary: StudentAttendanceSummary(total: 1, present: 0, absent: 1, late: 0, justified: 0, attendancePercentage: 0)
    )
}

private struct StaticDashboardRepository: StudentDashboardRepository {
    let result: Result<StudentDashboard, StudentDashboardFailure>
    func load(context: StudentDashboardContext) async throws -> StudentDashboard { try result.get() }
    func loadSubjects(context: StudentDashboardContext) async throws -> [StudentDashboardSubject] { try result.get().subjects }
    func loadSubjectDetail(context: StudentDashboardContext, assignmentId: String) async throws -> StudentSubjectDetail { throw StudentDashboardFailure.unexpected }
    func loadSchedule(context: StudentDashboardContext) async throws -> [StudentDashboardScheduleEntry] { try result.get().schedule }
    func loadGrades(context: StudentDashboardContext, academicPeriodId: String?) async throws -> StudentGrades { throw StudentDashboardFailure.unexpected }
    func loadAttendance(context: StudentDashboardContext, filters: StudentAttendanceFilters) async throws -> StudentAttendance { throw StudentDashboardFailure.unexpected }
}

private actor NonCooperativeDashboardRepository: StudentDashboardRepository {
    private var pending: [String: CheckedContinuation<StudentDashboard, Never>] = [:]
    private var startedWaiters: [String: CheckedContinuation<Void, Never>] = [:]
    private var immediateResults: [String: StudentDashboard] = [:]

    func load(context: StudentDashboardContext) async throws -> StudentDashboard {
        if let immediate = immediateResults[context.schoolId] { return immediate }
        return await withCheckedContinuation { continuation in
            pending[context.schoolId] = continuation
            startedWaiters.removeValue(forKey: context.schoolId)?.resume()
        }
    }

    func waitUntilRequested(schoolID: String) async {
        guard pending[schoolID] == nil else { return }
        await withCheckedContinuation { continuation in
            startedWaiters[schoolID] = continuation
        }
    }

    func setImmediateResult(_ dashboard: StudentDashboard, for schoolID: String) {
        immediateResults[schoolID] = dashboard
    }

    func complete(_ dashboard: StudentDashboard, for schoolID: String) {
        pending.removeValue(forKey: schoolID)?.resume(returning: dashboard)
    }

    func loadSubjects(context: StudentDashboardContext) async throws -> [StudentDashboardSubject] { [] }
    func loadSubjectDetail(context: StudentDashboardContext, assignmentId: String) async throws -> StudentSubjectDetail { throw StudentDashboardFailure.unexpected }
    func loadSchedule(context: StudentDashboardContext) async throws -> [StudentDashboardScheduleEntry] { [] }
    func loadGrades(context: StudentDashboardContext, academicPeriodId: String?) async throws -> StudentGrades { throw StudentDashboardFailure.unexpected }
    func loadAttendance(context: StudentDashboardContext, filters: StudentAttendanceFilters) async throws -> StudentAttendance { throw StudentDashboardFailure.unexpected }
}

private actor SingleFlightSubjectsRepository: StudentSubjectsRepository {
    private var requests = 0
    private var pending: CheckedContinuation<[StudentDashboardSubject], any Error>?
    private var startedWaiter: CheckedContinuation<Void, Never>?

    func loadSubjects(context: StudentDashboardContext) async throws -> [StudentDashboardSubject] {
        requests += 1
        startedWaiter?.resume()
        startedWaiter = nil
        return try await withCheckedThrowingContinuation { pending = $0 }
    }

    func requestCount() -> Int { requests }

    func waitUntilRequested() async {
        guard requests == 0 else { return }
        await withCheckedContinuation { startedWaiter = $0 }
    }

    func complete(with subjects: [StudentDashboardSubject]) {
        pending?.resume(returning: subjects)
        pending = nil
    }

    func loadSubjectDetail(context: StudentDashboardContext, assignmentId: String) async throws -> StudentSubjectDetail { throw StudentDashboardFailure.unexpected }
}

private actor SingleFlightAcademicModulesRepository: StudentDashboardRepository {
    private var counts = ["subjects": 0, "schedule": 0, "grades": 0, "attendance": 0]
    private var started: [String: CheckedContinuation<Void, Never>] = [:]
    private var subjectResult: CheckedContinuation<[StudentDashboardSubject], any Error>?
    private var scheduleResult: CheckedContinuation<[StudentDashboardScheduleEntry], any Error>?
    private var gradesResult: CheckedContinuation<StudentGrades, any Error>?
    private var attendanceResult: CheckedContinuation<StudentAttendance, any Error>?

    func loadSubjects(context: StudentDashboardContext) async throws -> [StudentDashboardSubject] {
        counts["subjects", default: 0] += 1
        started.removeValue(forKey: "subjects")?.resume()
        return try await withCheckedThrowingContinuation { subjectResult = $0 }
    }

    func loadSchedule(context: StudentDashboardContext) async throws -> [StudentDashboardScheduleEntry] {
        counts["schedule", default: 0] += 1
        started.removeValue(forKey: "schedule")?.resume()
        return try await withCheckedThrowingContinuation { scheduleResult = $0 }
    }

    func loadGrades(context: StudentDashboardContext, academicPeriodId: String?) async throws -> StudentGrades {
        counts["grades", default: 0] += 1
        started.removeValue(forKey: "grades")?.resume()
        return try await withCheckedThrowingContinuation { gradesResult = $0 }
    }

    func loadAttendance(context: StudentDashboardContext, filters: StudentAttendanceFilters) async throws -> StudentAttendance {
        counts["attendance", default: 0] += 1
        started.removeValue(forKey: "attendance")?.resume()
        return try await withCheckedThrowingContinuation { attendanceResult = $0 }
    }

    func waitUntilRequested(_ module: String) async {
        guard counts[module, default: 0] == 0 else { return }
        await withCheckedContinuation { started[module] = $0 }
    }

    func requestCounts() -> [String: Int] { counts }

    func completeSubjects(_ value: [StudentDashboardSubject]) {
        subjectResult?.resume(returning: value)
        subjectResult = nil
    }

    func completeSchedule(_ value: [StudentDashboardScheduleEntry]) {
        scheduleResult?.resume(returning: value)
        scheduleResult = nil
    }

    func completeGrades(_ value: StudentGrades) {
        gradesResult?.resume(returning: value)
        gradesResult = nil
    }

    func completeAttendance(_ value: StudentAttendance) {
        attendanceResult?.resume(returning: value)
        attendanceResult = nil
    }

    func load(context: StudentDashboardContext) async throws -> StudentDashboard {
        throw StudentDashboardFailure.unexpected
    }

    func loadSubjectDetail(context: StudentDashboardContext, assignmentId: String) async throws -> StudentSubjectDetail {
        throw StudentDashboardFailure.unexpected
    }
}

private struct StaticAcademicDashboardRepository: StudentDashboardRepository {
    let grades: Result<StudentGrades, StudentDashboardFailure>
    let attendance: Result<StudentAttendance, StudentDashboardFailure>

    func load(context: StudentDashboardContext) async throws -> StudentDashboard { throw StudentDashboardFailure.unexpected }
    func loadSubjects(context: StudentDashboardContext) async throws -> [StudentDashboardSubject] { throw StudentDashboardFailure.unexpected }
    func loadSubjectDetail(context: StudentDashboardContext, assignmentId: String) async throws -> StudentSubjectDetail { throw StudentDashboardFailure.unexpected }
    func loadSchedule(context: StudentDashboardContext) async throws -> [StudentDashboardScheduleEntry] { throw StudentDashboardFailure.unexpected }
    func loadGrades(context: StudentDashboardContext, academicPeriodId: String?) async throws -> StudentGrades { try grades.get() }
    func loadAttendance(context: StudentDashboardContext, filters: StudentAttendanceFilters) async throws -> StudentAttendance { try attendance.get() }
}

private actor DeferredAttendanceRepository: StudentDashboardRepository {
    private var pending: [String: CheckedContinuation<StudentAttendance, any Error>] = [:]
    private var startedWaiters: [String: CheckedContinuation<Void, Never>] = [:]

    func load(context: StudentDashboardContext) async throws -> StudentDashboard {
        throw StudentDashboardFailure.unexpected
    }

    func loadSubjects(context: StudentDashboardContext) async throws -> [StudentDashboardSubject] { throw StudentDashboardFailure.unexpected }
    func loadSubjectDetail(context: StudentDashboardContext, assignmentId: String) async throws -> StudentSubjectDetail { throw StudentDashboardFailure.unexpected }
    func loadSchedule(context: StudentDashboardContext) async throws -> [StudentDashboardScheduleEntry] { throw StudentDashboardFailure.unexpected }
    func loadGrades(context: StudentDashboardContext, academicPeriodId: String?) async throws -> StudentGrades { throw StudentDashboardFailure.unexpected }

    func loadAttendance(context: StudentDashboardContext, filters: StudentAttendanceFilters) async throws -> StudentAttendance {
        try await withCheckedThrowingContinuation { continuation in
            pending[context.schoolId] = continuation
            startedWaiters.removeValue(forKey: context.schoolId)?.resume()
        }
    }

    func waitUntilRequested(schoolID: String) async {
        guard pending[schoolID] == nil else { return }
        await withCheckedContinuation { continuation in
            startedWaiters[schoolID] = continuation
        }
    }

    func complete(_ attendance: StudentAttendance, schoolID: String) {
        pending.removeValue(forKey: schoolID)?.resume(returning: attendance)
    }
}

private struct UnauthorizedScheduleDashboardRepository: StudentDashboardRepository {
    func load(context: StudentDashboardContext) async throws -> StudentDashboard { throw StudentDashboardFailure.unexpected }
    func loadSubjects(context: StudentDashboardContext) async throws -> [StudentDashboardSubject] { throw StudentDashboardFailure.unexpected }
    func loadSubjectDetail(context: StudentDashboardContext, assignmentId: String) async throws -> StudentSubjectDetail { throw StudentDashboardFailure.unexpected }
    func loadSchedule(context: StudentDashboardContext) async throws -> [StudentDashboardScheduleEntry] { throw StudentDashboardFailure.unauthorized }
    func loadGrades(context: StudentDashboardContext, academicPeriodId: String?) async throws -> StudentGrades { throw StudentDashboardFailure.unexpected }
    func loadAttendance(context: StudentDashboardContext, filters: StudentAttendanceFilters) async throws -> StudentAttendance { throw StudentDashboardFailure.unexpected }
}

private actor SequentialScheduleDashboardRepository: StudentDashboardRepository {
    private var results: [Result<[StudentDashboardScheduleEntry], StudentDashboardFailure>]

    init(results: [Result<[StudentDashboardScheduleEntry], StudentDashboardFailure>]) {
        self.results = results
    }

    func load(context: StudentDashboardContext) async throws -> StudentDashboard {
        throw StudentDashboardFailure.unexpected
    }

    func loadSubjects(context: StudentDashboardContext) async throws -> [StudentDashboardSubject] { throw StudentDashboardFailure.unexpected }
    func loadSubjectDetail(context: StudentDashboardContext, assignmentId: String) async throws -> StudentSubjectDetail { throw StudentDashboardFailure.unexpected }
    func loadGrades(context: StudentDashboardContext, academicPeriodId: String?) async throws -> StudentGrades { throw StudentDashboardFailure.unexpected }
    func loadAttendance(context: StudentDashboardContext, filters: StudentAttendanceFilters) async throws -> StudentAttendance { throw StudentDashboardFailure.unexpected }

    func loadSchedule(context: StudentDashboardContext) async throws -> [StudentDashboardScheduleEntry] {
        guard !results.isEmpty else { throw StudentDashboardFailure.unexpected }
        return try results.removeFirst().get()
    }
}

private actor RotatingDashboardAuthenticationRepository: AuthenticationRepository {
    private var refreshes = 0
    private var invalidated: [String] = []
    private let refreshError: AuthenticationError?
    private let invalidationError: AuthenticationError?

    init(refreshError: AuthenticationError? = nil, invalidationError: AuthenticationError? = nil) {
        self.refreshError = refreshError
        self.invalidationError = invalidationError
    }

    func login(_ credentials: LoginCredentials) async throws -> AuthenticatedUserSnapshot { throw AuthenticationError.noActiveSession }
    func restoreSession() async throws -> AuthenticatedUserSnapshot? { nil }
    func currentUser() async -> AuthenticatedUserSnapshot? { nil }
    func revalidateAuthorizedContext() async throws -> AuthenticatedUserSnapshot { throw AuthenticationError.noActiveSession }
    func validAccessToken() async throws -> String { "synthetic-expired-access-token" }
    func refreshAccessToken(afterUnauthorizedAccessToken token: String) async throws -> String {
        refreshes += 1
        #expect(token == "synthetic-expired-access-token")
        if let refreshError { throw refreshError }
        return "synthetic-refreshed-access-token"
    }
    func invalidateSession(ifAccessToken token: String) async throws {
        invalidated.append(token)
        if let invalidationError { throw invalidationError }
    }
    func logout() async throws {}
    func logoutAll() async throws {}
    func refreshCount() -> Int { refreshes }
    func invalidatedTokens() -> [String] { invalidated }
}

private struct StaticDashboardAuthenticationRepository: AuthenticationRepository {
    func login(_ credentials: LoginCredentials) async throws -> AuthenticatedUserSnapshot { throw AuthenticationError.noActiveSession }
    func restoreSession() async throws -> AuthenticatedUserSnapshot? { nil }
    func currentUser() async -> AuthenticatedUserSnapshot? { nil }
    func revalidateAuthorizedContext() async throws -> AuthenticatedUserSnapshot { throw AuthenticationError.noActiveSession }
    func validAccessToken() async throws -> String { "synthetic-access-token" }
    func logout() async throws {}
    func logoutAll() async throws {}
}

private struct DashboardLiveAuthenticationRepository: AuthenticationRepository {
    let accessToken: String

    func login(_ credentials: LoginCredentials) async throws -> AuthenticatedUserSnapshot { throw AuthenticationError.noActiveSession }
    func restoreSession() async throws -> AuthenticatedUserSnapshot? { nil }
    func currentUser() async -> AuthenticatedUserSnapshot? { nil }
    func revalidateAuthorizedContext() async throws -> AuthenticatedUserSnapshot { throw AuthenticationError.noActiveSession }
    func validAccessToken() async throws -> String { accessToken }
    func logout() async throws {}
    func logoutAll() async throws {}
}

private struct DashboardLiveMobileLoginRequest: Encodable {
    let email: String
    let password: String
}

private struct DashboardLiveMobileLoginResponse: Decodable {
    let accessToken: String
    let sessionScope: String
}

private struct DashboardLiveIntegrationContext: Sendable {
    let baseUrl: String
    let email: String
    let password: String
    let guardianEmail: String
    let schoolId: String
    let otherSchoolId: String
    let studentId: String
}

private final class DashboardStubURLProtocol: URLProtocol, @unchecked Sendable {
    private struct StubResponse {
        let statusCode: Int
        let body: Data
    }

    nonisolated(unsafe) private static let lock = NSLock()
    nonisolated(unsafe) private static var response = StubResponse(statusCode: 200, body: Data())
    nonisolated(unsafe) private static var responseQueue: [StubResponse] = []
    nonisolated(unsafe) private static var lastCapturedRequest: URLRequest?
    nonisolated(unsafe) private static var captured: [URLRequest] = []
    nonisolated(unsafe) private static var holdResponse = false
    nonisolated(unsafe) private static var requestStarted = DispatchSemaphore(value: 0)
    nonisolated(unsafe) private static var requestStopped = DispatchSemaphore(value: 0)
    private var heldForCancellation = false

    static func setResponse(statusCode: Int, body: String) {
        lock.lock()
        response = StubResponse(statusCode: statusCode, body: Data(body.utf8))
        responseQueue = []
        lastCapturedRequest = nil
        captured = []
        holdResponse = false
        lock.unlock()
    }

    static func setResponses(_ responses: [(Int, String)]) {
        lock.lock()
        responseQueue = responses.map { StubResponse(statusCode: $0.0, body: Data($0.1.utf8)) }
        if let first = responseQueue.first { response = first }
        lastCapturedRequest = nil
        captured = []
        holdResponse = false
        lock.unlock()
    }

    static func holdNextResponseUntilCancelled() {
        lock.lock()
        holdResponse = true
        lastCapturedRequest = nil
        requestStarted = DispatchSemaphore(value: 0)
        requestStopped = DispatchSemaphore(value: 0)
        lock.unlock()
    }

    static func waitForRequestStart() async -> Bool {
        let signal = currentRequestStartedSignal()
        return await withCheckedContinuation { continuation in
            DispatchQueue.global().async {
                continuation.resume(returning: signal.wait(timeout: .now() + 2) == .success)
            }
        }
    }

    static func waitForRequestStop() async -> Bool {
        let signal = currentRequestStoppedSignal()
        return await withCheckedContinuation { continuation in
            DispatchQueue.global().async {
                continuation.resume(returning: signal.wait(timeout: .now() + 2) == .success)
            }
        }
    }

    private static func currentRequestStartedSignal() -> DispatchSemaphore {
        lock.lock()
        defer { lock.unlock() }
        return requestStarted
    }

    private static func currentRequestStoppedSignal() -> DispatchSemaphore {
        lock.lock()
        defer { lock.unlock() }
        return requestStopped
    }

    static func lastRequest() -> URLRequest? {
        lock.lock()
        defer { lock.unlock() }
        return lastCapturedRequest
    }

    static func capturedRequests() -> [URLRequest] {
        lock.lock()
        defer { lock.unlock() }
        return captured
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.lock.lock()
        let stub = Self.responseQueue.isEmpty ? Self.response : Self.responseQueue.removeFirst()
        let shouldHold = Self.holdResponse
        let startedSignal = Self.requestStarted
        Self.lastCapturedRequest = request
        Self.captured.append(request)
        Self.lock.unlock()

        if shouldHold {
            heldForCancellation = true
            startedSignal.signal()
            return
        }

        guard let url = request.url,
              let response = HTTPURLResponse(
                url: url,
                statusCode: stub.statusCode,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
              ) else {
            client?.urlProtocol(self, didFailWithError: HTTPClientError.invalidResponse)
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        if !stub.body.isEmpty { client?.urlProtocol(self, didLoad: stub.body) }
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {
        guard heldForCancellation else { return }
        Self.currentRequestStoppedSignal().signal()
    }
}
