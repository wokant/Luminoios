import SwiftUI
import Foundation

struct StudentScheduleView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.locale) private var locale
    @ObservedObject var viewModel: StudentScheduleViewModel
    let context: StudentDashboardContext
    @State private var selectedDay = Self.currentISOWeekday

    var body: some View {
        Group {
            switch viewModel.state {
            case .idle, .loading:
                ProgressView("Cargando horario")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .empty:
                ContentUnavailableView("Horario", systemImage: "calendar", description: Text("No hay horarios disponibles."))
            case .success(let entries):
                scheduleContent(entries)
            case .failure:
                VStack(spacing: 12) {
                    ContentUnavailableView("No se pudo cargar el horario", systemImage: "wifi.exclamationmark", description: Text("Comprueba tu conexión e inténtalo de nuevo."))
                    Button("Reintentar") { Task { await viewModel.load(context: context) } }
                        .buttonStyle(.borderedProminent)
                        .tint(LuminoColors.academicInteraction)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(LuminoColors.canvas(for: colorScheme))
        .safeAreaInset(edge: .top, spacing: 0) { OfflineSnapshotStatusBanner() }
        .task(id: context.schoolId) { await viewModel.load(context: context) }
        .accessibilityIdentifier("studentSchedule")
    }

    private func scheduleContent(_ entries: [StudentDashboardScheduleEntry]) -> some View {
        let dayEntries = entries.filter { Int($0.dayOfWeek) == selectedDay }
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 12) {
                    Button("Día anterior", systemImage: "chevron.left") {
                        selectedDay = selectedDay == 1 ? 7 : selectedDay - 1
                    }
                    .labelStyle(.iconOnly)
                    .accessibilityLabel("Día anterior")
                    .accessibilityIdentifier("studentSchedulePreviousDay")
                    Text(StudentDashboardFormatting.weekdayName(Double(selectedDay), locale: locale))
                        .font(.title3.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .accessibilityAddTraits(.isHeader)
                    Button("Día siguiente", systemImage: "chevron.right") {
                        selectedDay = selectedDay == 7 ? 1 : selectedDay + 1
                    }
                    .labelStyle(.iconOnly)
                    .accessibilityLabel("Día siguiente")
                    .accessibilityIdentifier("studentScheduleNextDay")
                }
                .buttonStyle(.bordered)
                if dayEntries.isEmpty {
                    ContentUnavailableView("No hay clases programadas para este día.", systemImage: "calendar")
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(dayEntries.enumerated()), id: \.offset) { index, entry in
                            if index > 0 { Divider().padding(.vertical, 12) }
                            VStack(alignment: .leading, spacing: 6) {
                                Text("\(StudentDashboardFormatting.timeOrDateTime(entry.startsAt, locale: locale, includeDate: false)) – \(StudentDashboardFormatting.timeOrDateTime(entry.endsAt, locale: locale, includeDate: false))")
                                    .font(.subheadline.weight(.semibold).monospacedDigit())
                                HStack {
                                    SubjectVisualBadge(iconKey: entry.iconKey, colorKey: entry.colorKey)
                                    Text(entry.subjectName).font(.headline).fixedSize(horizontal: false, vertical: true)
                                }
                                if !entry.teacherFirstName.isEmpty || !entry.teacherLastName.isEmpty {
                                    Text("\(entry.teacherFirstName) \(entry.teacherLastName)")
                                        .font(.subheadline).foregroundStyle(LuminoColors.secondaryText(for: colorScheme))
                                }
                                if let room = entry.room, !room.isEmpty {
                                    Label(room, systemImage: "mappin.and.ellipse")
                                        .font(.caption).foregroundStyle(LuminoColors.mutedText(for: colorScheme))
                                }
                            }
                            .padding(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(LuminoColors.surface(for: colorScheme), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .refreshable { await viewModel.load(context: context) }
    }

    private static var currentISOWeekday: Int {
        let weekday = Calendar.current.component(.weekday, from: .now)
        return weekday == 1 ? 7 : weekday - 1
    }
}

#if DEBUG
#Preview("Horarios · contenido ES · claro") {
    StudentAcademicPreviewHost(scenario: .content) { models in StudentScheduleView(viewModel: models.schedule, context: StudentAcademicPreviewFixtures.context) }
        .environment(\.locale, Locale(identifier: "es")).preferredColorScheme(.light)
}

#Preview("Horarios · offline EN · oscuro") {
    StudentAcademicPreviewHost(scenario: .offline) { models in StudentScheduleView(viewModel: models.schedule, context: StudentAcademicPreviewFixtures.context) }
        .environment(\.locale, Locale(identifier: "en")).preferredColorScheme(.dark)
}

#Preview("Horarios · vacío") {
    StudentAcademicPreviewHost(scenario: .empty) { models in StudentScheduleView(viewModel: models.schedule, context: StudentAcademicPreviewFixtures.context) }
}

#Preview("Horarios · error de conexión") {
    StudentAcademicPreviewHost(scenario: .unavailable) { models in StudentScheduleView(viewModel: models.schedule, context: StudentAcademicPreviewFixtures.context) }
}

#Preview("Horarios · carga") {
    StudentAcademicPreviewHost(scenario: .loading) { models in StudentScheduleView(viewModel: models.schedule, context: StudentAcademicPreviewFixtures.context) }
}
#endif
