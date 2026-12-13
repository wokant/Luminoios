import SwiftUI
import Foundation

struct StudentDashboardView: View {
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var viewModel: StudentDashboardFeatureViewModel
    let gradesViewModel: StudentGradesViewModel
    let attendanceViewModel: StudentAttendanceViewModel
    let context: StudentDashboardContext
    let contextGeneration: UUID
    var onAttendanceDestinationChange: ((Bool) -> Void)? = nil
    var onAttendancePeriodSelectionChange: ((String) -> Void)? = nil

    var body: some View {
        Group {
            switch viewModel.state {
            case .idle, .loading:
                loadingState
            case .success(let dashboard):
                dashboardContent(dashboard)
            case .empty(let dashboard):
                dashboardContent(dashboard, isEmptyEnrollment: true)
            case .failure(let failure):
                failureState(failure)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(LuminoColors.canvas(for: colorScheme))
        .accessibilityIdentifier("studentDashboard")
    }

    private var loadingState: some View {
        VStack(spacing: 16) {
            ProgressView()
                .tint(LuminoColors.loadingIndicator(for: colorScheme))
            Text("Cargando información académica")
                .font(.body)
                .foregroundStyle(LuminoColors.secondaryText(for: colorScheme))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("studentDashboardLoading")
    }

    private func dashboardContent(_ dashboard: StudentDashboard, isEmptyEnrollment: Bool = false) -> some View {
        StudentDashboardContentView(
            dashboard: dashboard,
            isEmptyEnrollment: isEmptyEnrollment,
            viewModel: viewModel,
            gradesViewModel: gradesViewModel,
            attendanceViewModel: attendanceViewModel,
            context: context,
            contextGeneration: contextGeneration,
            onAttendanceDestinationChange: onAttendanceDestinationChange,
            onAttendancePeriodSelectionChange: onAttendancePeriodSelectionChange
        )
    }

    private func failureState(_ failure: StudentDashboardFailure) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                StudentDashboardMessageCard(
                    title: "No se pudo cargar el dashboard",
                    message: message(for: failure),
                    symbol: "exclamationmark.triangle"
                )
                Button {
                    Task { await viewModel.load(context: context) }
                } label: {
                    Label("Reintentar", systemImage: "arrow.clockwise")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(LuminoColors.academicInteraction)
                .accessibilityIdentifier("studentDashboardRetry")
            }
            .padding(20)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .refreshable { await viewModel.load(context: context) }
        .accessibilityIdentifier("studentDashboardFailure")
    }

    private func message(for failure: StudentDashboardFailure) -> LocalizedStringKey {
        switch failure {
        case .networkUnavailable:
            "Comprueba tu conexión e inténtalo de nuevo."
        case .rateLimited:
            "Se alcanzó el límite de solicitudes. Espera un momento e inténtalo de nuevo."
        case .secureStorage:
            "Por seguridad, no podemos confirmar el estado de la sesión. Inténtalo de nuevo más tarde."
        case .unauthorized:
            "Tu sesión ya no está disponible. Vuelve a iniciar sesión."
        case .institutionAccessDenied:
            "No tienes acceso académico a la institución seleccionada."
        case .invalidAcademicYear:
            "No se pudo cargar el año académico seleccionado."
        case .server, .unexpected:
            "Inténtalo de nuevo más tarde."
        }
    }
}

#if DEBUG
#Preview("Dashboard · contenido ES · claro") {
    StudentAcademicPreviewHost(scenario: .content, loadsDashboard: true) { models in
        StudentDashboardView(viewModel: models.dashboard, gradesViewModel: models.grades, attendanceViewModel: models.attendance, context: StudentAcademicPreviewFixtures.context, contextGeneration: UUID())
    }
    .environment(\.locale, Locale(identifier: "es"))
    .preferredColorScheme(.light)
}
#endif

#if DEBUG
#Preview("Dashboard · offline parcial EN · oscuro") {
    StudentAcademicPreviewHost(scenario: .offline, loadsDashboard: true) { models in
        StudentDashboardView(viewModel: models.dashboard, gradesViewModel: models.grades, attendanceViewModel: models.attendance, context: StudentAcademicPreviewFixtures.context, contextGeneration: UUID())
    }
    .environment(\.locale, Locale(identifier: "en"))
    .preferredColorScheme(.dark)
}

#Preview("Dashboard · sin matrícula") {
    StudentAcademicPreviewHost(scenario: .empty, loadsDashboard: true) { models in
        StudentDashboardView(viewModel: models.dashboard, gradesViewModel: models.grades, attendanceViewModel: models.attendance, context: StudentAcademicPreviewFixtures.context, contextGeneration: UUID())
    }
}

#Preview("Dashboard · conexión requerida") {
    StudentAcademicPreviewHost(scenario: .unavailable, loadsDashboard: true) { models in
        StudentDashboardView(viewModel: models.dashboard, gradesViewModel: models.grades, attendanceViewModel: models.attendance, context: StudentAcademicPreviewFixtures.context, contextGeneration: UUID())
    }
}
#endif
