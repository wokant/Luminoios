import SwiftUI

struct GuardianChildSelectionView: View {
    @ObservedObject var router: AppRouter
    @ObservedObject var viewModel: GuardianContextSelectionViewModel
    @ObservedObject var dashboardViewModel: GuardianDashboardViewModel
    @ObservedObject var subjectsViewModel: GuardianSubjectsViewModel
    @ObservedObject var subjectDetailViewModel: GuardianSubjectDetailViewModel
    @ObservedObject var scheduleViewModel: GuardianScheduleViewModel
    @ObservedObject var gradesViewModel: GuardianProgressViewModel
    @ObservedObject var attendanceViewModel: GuardianProgressViewModel
    @ObservedObject var progressViewModel: GuardianProgressViewModel
    @ObservedObject var tasksViewModel: GuardianTasksViewModel
    @ObservedObject var newsViewModel: GuardianNewsViewModel
    @ObservedObject var eventsViewModel: GuardianEventsViewModel
    @ObservedObject var notificationsViewModel: GuardianNotificationsViewModel
    @State private var destination: GuardianAcademicDestination?

    private var selectionKey: String {
        "\(router.snapshot?.profile.id ?? "signed-out")|\(router.activeContext?.schoolID ?? "no-school")|\(router.activeContext?.role.rawValue ?? "no-role")|\(router.contextGeneration)"
    }

    var body: some View {
        content
            .navigationDestination(item: $destination) { route in
                switch route {
                case let .subjects(studentID, yearID):
                    GuardianSubjectsScreen(
                        viewModel: subjectsViewModel,
                        userID: router.snapshot?.profile.id ?? "",
                        schoolID: router.activeContext?.schoolID ?? "",
                        studentID: studentID,
                        academicYearID: yearID,
                        onOpenSubject: { subject in destination = .subjectDetail(studentID, subject.assignmentID, yearID) }
                    )
                case let .subjectDetail(studentID, assignmentID, yearID):
                    GuardianSubjectDetailScreen(
                        viewModel: subjectDetailViewModel,
                        userID: router.snapshot?.profile.id ?? "",
                        schoolID: router.activeContext?.schoolID ?? "",
                        studentID: studentID,
                        assignmentID: assignmentID,
                        academicYearID: yearID
                    )
                case let .messages(studentID):
                    MessagingScreen(role: .guardian, school: router.activeContext?.schoolID ?? "",
                        user: router.snapshot?.profile.id ?? "", student: studentID)
                case let .finance(studentID):
                    GuardianFinanceScreen(school: router.activeContext?.schoolID ?? "", user: router.snapshot?.profile.id ?? "", student: studentID)
                case let .reports(studentID):
                    PublishedReportsScreen(schoolID: router.activeContext?.schoolID ?? "",
                        userID: router.snapshot?.profile.id ?? "", audience: .guardian(studentID: studentID))
                case .notifications:
                    GuardianNotificationsScreen(model: notificationsViewModel, userID: router.snapshot?.profile.id ?? "",
                        schoolID: router.activeContext?.schoolID ?? "")
                case let .content(feature, studentID, yearID):
                    GuardianContentScreen(viewModel: contentModel(feature), userID: router.snapshot?.profile.id ?? "",
                        schoolID: router.activeContext?.schoolID ?? "", studentID: studentID, yearID: yearID)
                case let .progress(feature, studentID, yearID):
                    GuardianProgressScreen(
                        viewModel: progressModel(feature), userID: router.snapshot?.profile.id ?? "",
                        schoolID: router.activeContext?.schoolID ?? "", studentID: studentID, yearID: yearID
                    )
                case let .schedule(studentID, yearID):
                    GuardianScheduleScreen(
                        viewModel: scheduleViewModel,
                        userID: router.snapshot?.profile.id ?? "",
                        schoolID: router.activeContext?.schoolID ?? "",
                        studentID: studentID,
                        academicYearID: yearID
                    )
                }
            }
            .task(id: selectionKey) {
                guard let userID = router.snapshot?.profile.id,
                      let context = router.activeContext,
                      context.role == .guardian else {
                    viewModel.clear()
                    return
                }
                if case .content = viewModel.visibleState(for: userID, schoolID: context.schoolID) {
                    return
                }
                viewModel.load(profileID: userID, schoolID: context.schoolID)
            }
            .onChange(of: router.contextGeneration) {
                destination = nil
                viewModel.clear()
                dashboardViewModel.clear()
                subjectsViewModel.clear()
                subjectDetailViewModel.clear()
                scheduleViewModel.clear()
        gradesViewModel.clear()
        attendanceViewModel.clear()
        progressViewModel.clear()
                tasksViewModel.clear()
                newsViewModel.clear()
                eventsViewModel.clear()
                notificationsViewModel.clear()
            }
    }

    @ViewBuilder
    private var content: some View {
        let state = viewModel.visibleState(for: router.snapshot?.profile.id, schoolID: router.activeContext?.schoolID)
        if case let .content(context, selectedChildID) = state,
           let selectedChildID,
           context.children.contains(where: { $0.studentID == selectedChildID }),
           let profileID = router.snapshot?.profile.id,
           let activeContext = router.activeContext {
            let dashboardState = dashboardViewModel.visibleState(profileID: profileID, schoolID: activeContext.schoolID, studentID: selectedChildID)
            let yearID: String = {
                switch dashboardState {
                case let .content(dashboard), let .empty(dashboard): dashboard.enrollment?.academicYear.id ?? ""
                default: ""
                }
            }()
            GuardianDashboardView(
                institutionName: context.institution.name,
                state: dashboardViewModel.visibleState(profileID: profileID, schoolID: activeContext.schoolID, studentID: selectedChildID),
                onChangeChild: {
                    dashboardViewModel.clear()
                    subjectsViewModel.clear()
                    subjectDetailViewModel.clear()
                    scheduleViewModel.clear()
                    gradesViewModel.clear()
                    attendanceViewModel.clear()
                    progressViewModel.clear()
                tasksViewModel.clear()
                newsViewModel.clear()
                eventsViewModel.clear()
                notificationsViewModel.clear()
                    viewModel.clearSelectedChild()
                },
                onRetry: { dashboardViewModel.load(profileID: profileID, schoolID: activeContext.schoolID, studentID: selectedChildID) },
                onChangeInstitution: router.showInstitutionSelection,
                onChangeRole: router.showRoleSelection,
                onLogout: router.logout,
                tasksState: tasksViewModel.visibleState(userID: profileID, schoolID: activeContext.schoolID, studentID: selectedChildID, yearID: yearID),
                eventsState: eventsViewModel.visibleState(userID: profileID, schoolID: activeContext.schoolID, studentID: selectedChildID, yearID: yearID),
                onOpenSubjects: {
                    guard let yearID = dashboardViewModel.currentAcademicYearID else { return }
                    destination = .subjects(selectedChildID, yearID)
                },
                onOpenSchedule: {
                    guard let yearID = dashboardViewModel.currentAcademicYearID else { return }
                    destination = .schedule(selectedChildID, yearID)
                },
                onOpenProgress: { feature in
                    guard let yearID = dashboardViewModel.currentAcademicYearID else { return }
                    destination = .progress(feature, selectedChildID, yearID)
                },
                onOpenContent: { feature in
                    guard let yearID = dashboardViewModel.currentAcademicYearID else { return }
                    destination = .content(feature, selectedChildID, yearID)
                },
                onOpenNotifications: { destination = .notifications },
                onOpenReports: { destination = .reports(selectedChildID) },
                onOpenFinance: { destination = .finance(selectedChildID) },
                onOpenMessages: { destination = .messages(selectedChildID) }
            )
            .task(id: "\(profileID)|\(activeContext.schoolID)|\(selectedChildID)|\(yearID)") {
                guard !yearID.isEmpty else { return }
                tasksViewModel.load(userID: profileID, schoolID: activeContext.schoolID, studentID: selectedChildID, yearID: yearID)
                eventsViewModel.load(userID: profileID, schoolID: activeContext.schoolID, studentID: selectedChildID, yearID: yearID)
            }
        } else {
            GuardianChildSelectionScreenContent(
                institutionName: router.selectedInstitution?.school.name,
                state: state,
                onSelect: select,
                onRetry: retry,
                onChangeInstitution: router.showInstitutionSelection,
                onChangeRole: router.showRoleSelection,
                onLogout: router.logout
            )
        }
    }

    private func progressModel(_ feature: GuardianProgressFeature) -> GuardianProgressViewModel {
        switch feature {
        case .grades: gradesViewModel
        case .attendance: attendanceViewModel
        case .progress: progressViewModel
        }
    }

    private func contentModel(_ feature: GuardianContentFeature) -> GuardianContentViewModel {
        switch feature {
        case .tasks: tasksViewModel
        case .news: newsViewModel
        case .events: eventsViewModel
        }
    }

    private func select(_ child: GuardianChild) {
        guard let userID = router.snapshot?.profile.id,
              let context = router.activeContext,
              context.role == .guardian else { return }
        dashboardViewModel.clear()
        subjectsViewModel.clear()
        subjectDetailViewModel.clear()
        scheduleViewModel.clear()
        gradesViewModel.clear()
        attendanceViewModel.clear()
        progressViewModel.clear()
                tasksViewModel.clear()
                newsViewModel.clear()
                eventsViewModel.clear()
                notificationsViewModel.clear()
        viewModel.select(child)
        dashboardViewModel.load(profileID: userID, schoolID: context.schoolID, studentID: child.studentID)
    }

    private func retry() {
        guard let userID = router.snapshot?.profile.id,
              let context = router.activeContext,
              context.role == .guardian else { return }
        viewModel.load(profileID: userID, schoolID: context.schoolID)
    }
}

private enum GuardianAcademicDestination: Hashable {
    case subjects(String, String)
    case subjectDetail(String, String, String)
    case schedule(String, String)
    case progress(GuardianProgressFeature, String, String)
    case content(GuardianContentFeature, String, String)
    case notifications
    case reports(String)
    case finance(String)
    case messages(String)
}

struct GuardianChildSelectionScreenContent: View {
    @Environment(\.colorScheme) private var colorScheme
    let institutionName: String?
    let state: GuardianContextSelectionState
    let onSelect: (GuardianChild) -> Void
    let onRetry: () -> Void
    let onChangeInstitution: () -> Void
    let onChangeRole: () -> Void
    let onLogout: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                BrandLogoView().frame(width: 88, height: 70).accessibilityHidden(true)
                Text("guardian_select_child_title")
                    .font(.system(.title2, design: .rounded, weight: .bold))
                    .foregroundStyle(LuminoColors.primaryText(for: colorScheme))
                    .accessibilityAddTraits(.isHeader)
                if let institutionName {
                    Text(institutionName).font(.headline).foregroundStyle(LuminoColors.secondaryText(for: colorScheme))
                }
                GuardianChildSelectionStateContent(
                    state: state,
                    onSelect: onSelect,
                    onRetry: onRetry
                )
                ContextActionButton(
                    title: "guardian_change_institution", systemImage: "building.2",
                    identifier: "guardianChangeInstitutionButton",
                    iconColor: LuminoColors.interactiveText(for: colorScheme),
                    action: onChangeInstitution
                )
                ContextActionButton(
                    title: "guardian_change_role", systemImage: "person.crop.circle",
                    identifier: "guardianChangeRoleButton",
                    iconColor: LuminoColors.interactiveText(for: colorScheme),
                    action: onChangeRole
                )
                ContextActionButton(
                    title: "guardian_sign_out", systemImage: "rectangle.portrait.and.arrow.right",
                    identifier: "guardianLogoutButton",
                    iconColor: LuminoColors.destructiveActionText(for: colorScheme),
                    action: onLogout
                )
            }
            .frame(maxWidth: 520, alignment: .leading)
            .frame(maxWidth: .infinity)
            .padding(24)
        }
        .background(LuminoColors.canvas(for: colorScheme).ignoresSafeArea())
        .accessibilityIdentifier("guardianChildSelectionScreen")
    }
}

private struct GuardianChildSelectionStateContent: View {
    @Environment(\.colorScheme) private var colorScheme
    let state: GuardianContextSelectionState
    let onSelect: (GuardianChild) -> Void
    let onRetry: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch state {
            case .loading:
                ProgressView().tint(LuminoColors.loadingIndicator(for: colorScheme))
                Text("guardian_context_loading")
            case let .content(context, selectedChildID):
                ForEach(context.children) { child in
                    Button { onSelect(child) } label: {
                        HStack {
                            Text(child.displayName).font(.headline)
                            Spacer()
                            if selectedChildID == child.studentID { Image(systemName: "checkmark.circle.fill") }
                        }
                        .foregroundStyle(LuminoColors.primaryText(for: colorScheme))
                        .padding(16)
                        .background(LuminoColors.surface(for: colorScheme), in: RoundedRectangle(cornerRadius: 16))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("guardianChild-\(child.studentID)")
                }
                if selectedChildID != nil {
                    Text("guardian_child_selected")
                        .font(.footnote)
                        .foregroundStyle(LuminoColors.secondaryText(for: colorScheme))
                }
            case .empty:
                Label("guardian_no_children", systemImage: "person.crop.circle.badge.questionmark")
                    .foregroundStyle(LuminoColors.secondaryText(for: colorScheme))
            case .connectionRequired:
                VStack(alignment: .leading, spacing: 12) {
                    Text("guardian_connection_required_title").font(.headline)
                    Text("guardian_connection_required_message")
                    Button("guardian_retry_connection", action: onRetry).buttonStyle(.borderedProminent)
                }
            case .error:
                VStack(alignment: .leading, spacing: 12) {
                    Text("guardian_context_error")
                Button("guardian_retry", action: onRetry).buttonStyle(.borderedProminent)
                }
            }
        }
    }
}

#if DEBUG
#Preview("Guardian · selección · ES · claro") {
    GuardianChildSelectionPreviewHost(state: GuardianChildSelectionPreviewFixtures.content)
        .environment(\.locale, Locale(identifier: "es"))
        .preferredColorScheme(.light)
}

#Preview("Guardian · sin hijos · EN · oscuro") {
    GuardianChildSelectionPreviewHost(state: .empty)
        .environment(\.locale, Locale(identifier: "en"))
        .preferredColorScheme(.dark)
}

#Preview("Guardian · conexión requerida") {
    GuardianChildSelectionPreviewHost(state: .connectionRequired)
        .preferredColorScheme(.light)
}

#Preview("Guardian · carga") {
    GuardianChildSelectionPreviewHost(state: .loading)
        .preferredColorScheme(.light)
}

#Preview("Guardian · error · EN") {
    GuardianChildSelectionPreviewHost(state: .error)
        .environment(\.locale, Locale(identifier: "en"))
        .preferredColorScheme(.dark)
}
#endif
