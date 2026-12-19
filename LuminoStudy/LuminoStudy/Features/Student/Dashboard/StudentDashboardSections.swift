import SwiftUI

struct StudentDashboardSectionCard<Content: View>: View {
    @Environment(\.colorScheme) private var colorScheme
    let title: LocalizedStringKey
    let symbol: String
    let identifier: String
    let content: Content

    init(
        title: LocalizedStringKey,
        symbol: String,
        identifier: String,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.symbol = symbol
        self.identifier = identifier
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(title, systemImage: symbol)
                .font(.title3.weight(.semibold))
                .foregroundStyle(LuminoColors.primaryText(for: colorScheme))
                .fixedSize(horizontal: false, vertical: true)
            content.foregroundStyle(LuminoColors.primaryText(for: colorScheme))
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(LuminoColors.surface(for: colorScheme), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(LuminoColors.controlBorder(for: colorScheme).opacity(0.35), lineWidth: 1)
        }
        .accessibilityIdentifier(identifier)
    }
}

struct StudentDashboardProfileHeader: View {
    @Environment(\.colorScheme) private var colorScheme
    let profile: StudentDashboardProfile

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Panel del estudiante")
                .font(.title2.weight(.bold))
                .foregroundStyle(LuminoColors.primaryText(for: colorScheme))
                .fixedSize(horizontal: false, vertical: true)
            Text("\(profile.firstName) \(profile.lastName)")
                .font(.title3.weight(.semibold))
                .foregroundStyle(LuminoColors.primaryText(for: colorScheme))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("studentDashboardStudentName")
            Label(profile.schoolName, systemImage: "building.2")
                .font(.subheadline)
                .foregroundStyle(LuminoColors.secondaryText(for: colorScheme))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("studentDashboardInstitution")
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(LuminoColors.selectedSurface(for: colorScheme), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

struct StudentDashboardEnrollmentSection: View {
    @Environment(\.colorScheme) private var colorScheme
    let enrollments: [StudentDashboardEnrollment]

    var body: some View {
        StudentDashboardSectionCard(title: "Año y curso", symbol: "calendar", identifier: "studentDashboardEnrollments") {
            if enrollments.isEmpty {
                emptyText("No hay matrículas académicas disponibles.")
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(Array(enrollments.enumerated()), id: \.offset) { index, enrollment in
                        if index > 0 { Divider() }
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(spacing: 8) {
                                Text(enrollment.academicYearName).font(.headline)
                                if enrollment.isCurrentAcademicYear {
                                    Text("Actual").font(.caption.weight(.semibold)).foregroundStyle(LuminoColors.interactiveText(for: colorScheme))
                                }
                            }
                            Text(classroomDescription(enrollment))
                                .font(.subheadline)
                                .foregroundStyle(LuminoColors.secondaryText(for: colorScheme))
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    private func classroomDescription(_ enrollment: StudentDashboardEnrollment) -> String {
        guard let gradeLevel = enrollment.gradeLevel, !gradeLevel.isEmpty else { return enrollment.classroomName }
        return "\(enrollment.classroomName) · \(gradeLevel)"
    }

    private func emptyText(_ text: LocalizedStringKey) -> some View {
        Text(text).font(.subheadline).foregroundStyle(LuminoColors.secondaryText(for: colorScheme)).fixedSize(horizontal: false, vertical: true)
    }
}

struct StudentDashboardGradeSummarySection: View {
    @Environment(\.colorScheme) private var colorScheme
    let summaries: [StudentDashboardGradeSummary]

    var body: some View {
        StudentDashboardSectionCard(title: "Resumen académico", symbol: "chart.bar", identifier: "studentDashboardSummary") {
            if summaries.isEmpty {
                emptyText("Aún no hay promedios publicados.")
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(Array(summaries.enumerated()), id: \.offset) { index, summary in
                        if index > 0 { Divider() }
                        HStack(alignment: .firstTextBaseline) {
                            Text(summary.period).font(.body.weight(.medium)).fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 12)
                            Text(StudentDashboardFormatting.number(summary.weightedAverage))
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(LuminoColors.interactiveText(for: colorScheme))
                        }
                    }
                }
            }
        }
    }

    private func emptyText(_ text: LocalizedStringKey) -> some View {
        Text(text).font(.subheadline).foregroundStyle(LuminoColors.secondaryText(for: colorScheme)).fixedSize(horizontal: false, vertical: true)
    }
}

struct StudentDashboardSubjectsSection: View {
    @Environment(\.colorScheme) private var colorScheme
    let subjects: [StudentDashboardSubject]

    var body: some View {
        StudentDashboardSectionCard(title: "Asignaturas", symbol: "books.vertical", identifier: "studentDashboardSubjects") {
            if subjects.isEmpty {
                emptyText("No hay asignaturas disponibles.")
            } else {
                ScrollView(.horizontal) {
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(Array(subjects.enumerated()), id: \.offset) { _, subject in
                            VStack(alignment: .leading, spacing: 5) {
                                Text(subject.name).font(.headline)
                                Text("\(subject.teacherFirstName) \(subject.teacherLastName)")
                                    .font(.subheadline).foregroundStyle(LuminoColors.secondaryText(for: colorScheme))
                                Text("\(subject.classroomName) · \(subject.academicYearName)")
                                    .font(.caption).foregroundStyle(LuminoColors.mutedText(for: colorScheme))
                            }
                            .padding(12)
                            .frame(width: 180, alignment: .leading)
                            .background(LuminoColors.selectedSurface(for: colorScheme), in: RoundedRectangle(cornerRadius: 12))
                        }
                    }
                }
                .scrollIndicators(.visible)
            }
        }
    }

    private func emptyText(_ text: LocalizedStringKey) -> some View {
        Text(text).font(.subheadline).foregroundStyle(LuminoColors.secondaryText(for: colorScheme)).fixedSize(horizontal: false, vertical: true)
    }
}

struct StudentDashboardScheduleSection: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.locale) private var locale
    let entries: [StudentDashboardScheduleEntry]

    var body: some View {
        StudentDashboardSectionCard(title: "Horario", symbol: "clock", identifier: "studentDashboardSchedule") {
            if entries.isEmpty {
                emptyText("No hay clases programadas.")
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(Array(entries.enumerated()), id: \.offset) { index, entry in
                        if index > 0 { Divider() }
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(StudentDashboardFormatting.weekdayName(entry.dayOfWeek, locale: locale)).font(.headline)
                                Spacer(minLength: 8)
                                Text("\(StudentDashboardFormatting.timeOrDateTime(entry.startsAt, locale: locale, includeDate: false)) – \(StudentDashboardFormatting.timeOrDateTime(entry.endsAt, locale: locale, includeDate: false))")
                                    .font(.subheadline.weight(.medium)).monospacedDigit()
                            }
                            Text(entry.subjectName).font(.body).fixedSize(horizontal: false, vertical: true)
                            Text("\(entry.teacherFirstName) \(entry.teacherLastName)")
                                .font(.subheadline).foregroundStyle(LuminoColors.secondaryText(for: colorScheme))
                            if let room = entry.room, !room.isEmpty {
                                Label(room, systemImage: "mappin.and.ellipse").font(.caption).foregroundStyle(LuminoColors.mutedText(for: colorScheme))
                            }
                        }
                    }
                }
            }
        }
    }

    private func emptyText(_ text: LocalizedStringKey) -> some View {
        Text(text).font(.subheadline).foregroundStyle(LuminoColors.secondaryText(for: colorScheme)).fixedSize(horizontal: false, vertical: true)
    }
}

struct StudentDashboardTasksSection: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.locale) private var locale
    let tasks: [StudentDashboardTask]

    var body: some View {
        StudentDashboardSectionCard(title: "Tareas y evaluaciones", symbol: "checkmark.square", identifier: "studentDashboardTasks") {
            if tasks.isEmpty {
                emptyText("No hay tareas disponibles.")
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(Array(tasks.enumerated()), id: \.offset) { index, task in
                        if index > 0 { Divider() }
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(alignment: .top, spacing: 8) {
                                Text(task.title).font(.headline).fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 4)
                            }
                            Text(task.subjectName).font(.subheadline).foregroundStyle(LuminoColors.secondaryText(for: colorScheme))
                            if let dueAt = task.dueAt {
                                Label {
                                    HStack(spacing: 4) {
                                        Text("Vence:")
                                        Text(StudentDashboardFormatting.dateOrDateTime(dueAt, locale: locale)).accessibilityLabel(Text(StudentDashboardFormatting.dateOrDateTime(dueAt, locale: locale)))
                                    }
                                } icon: { Image(systemName: "calendar") }
                                .font(.caption).foregroundStyle(LuminoColors.mutedText(for: colorScheme))
                            }
                        }
                    }
                }
            }
        }
    }

    private func emptyText(_ text: LocalizedStringKey) -> some View {
        Text(text).font(.subheadline).foregroundStyle(LuminoColors.secondaryText(for: colorScheme)).fixedSize(horizontal: false, vertical: true)
    }
}

struct StudentDashboardEventsSection: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.locale) private var locale
    let events: [StudentDashboardEvent]

    var body: some View {
        StudentDashboardSectionCard(title: "Eventos", symbol: "calendar.badge.clock", identifier: "studentDashboardEvents") {
            if events.isEmpty {
                emptyText("No hay eventos disponibles.")
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(Array(events.enumerated()), id: \.offset) { index, event in
                        if index > 0 { Divider() }
                        VStack(alignment: .leading, spacing: 5) {
                            Text(event.title).font(.headline).fixedSize(horizontal: false, vertical: true)
                            Text(StudentDashboardFormatting.dateOrDateTime(event.startsAt, locale: locale)).font(.subheadline).foregroundStyle(LuminoColors.secondaryText(for: colorScheme))
                            if let location = event.location, !location.isEmpty {
                                Label(location, systemImage: "mappin.and.ellipse").font(.caption).foregroundStyle(LuminoColors.mutedText(for: colorScheme))
                            }
                            if let description = event.description, !description.isEmpty {
                                Text(description).font(.subheadline).foregroundStyle(LuminoColors.secondaryText(for: colorScheme)).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
            }
        }
    }

    private func emptyText(_ text: LocalizedStringKey) -> some View {
        Text(text).font(.subheadline).foregroundStyle(LuminoColors.secondaryText(for: colorScheme)).fixedSize(horizontal: false, vertical: true)
    }
}

struct StudentDashboardGradesSection: View {
    @Environment(\.colorScheme) private var colorScheme
    let grades: [StudentDashboardGrade]

    var body: some View {
        StudentDashboardSectionCard(title: "Calificaciones", symbol: "checkmark.seal", identifier: "studentDashboardGrades") {
            if grades.isEmpty {
                emptyText("No hay calificaciones publicadas.")
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(Array(grades.enumerated()), id: \.offset) { index, grade in
                        if index > 0 { Divider() }
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(grade.assessmentName).font(.headline).fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 8)
                                Text(scoreDescription(grade)).font(.body.weight(.semibold)).monospacedDigit()
                            }
                            Text("\(grade.subjectName) · \(grade.periodName)")
                                .font(.subheadline).foregroundStyle(LuminoColors.secondaryText(for: colorScheme)).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
        }
    }

    private func scoreDescription(_ grade: StudentDashboardGrade) -> String {
        let score = grade.score.map(StudentDashboardFormatting.number) ?? String(localized: "Sin publicar")
        guard let maxScore = grade.maxScore else { return score }
        return "\(score) / \(StudentDashboardFormatting.number(maxScore))"
    }

    private func emptyText(_ text: LocalizedStringKey) -> some View {
        Text(text).font(.subheadline).foregroundStyle(LuminoColors.secondaryText(for: colorScheme)).fixedSize(horizontal: false, vertical: true)
    }
}

#if DEBUG
#Preview("Dashboard · perfil") {
    StudentDashboardProfileHeader(profile: StudentAcademicPreviewFixtures.dashboard().student)
}

#Preview("Dashboard · matrícula") {
    StudentDashboardEnrollmentSection(enrollments: StudentAcademicPreviewFixtures.dashboard().enrollments)
}

#Preview("Dashboard · resumen académico") {
    StudentDashboardGradeSummarySection(summaries: StudentAcademicPreviewFixtures.grades.summaries)
}

#Preview("Dashboard · asignaturas") {
    StudentDashboardSubjectsSection(subjects: [StudentAcademicPreviewFixtures.subject])
}

#Preview("Dashboard · horario") {
    StudentDashboardScheduleSection(entries: StudentAcademicPreviewFixtures.schedule)
}

#Preview("Dashboard · tareas") {
    StudentDashboardTasksSection(tasks: [StudentDashboardTask(
        id: "preview-task", title: "Actividad de prueba", description: nil, createdAt: "2026-03-10",
        dueAt: "2026-03-18", maxScore: "5", status: "PUBLISHED", studentStatus: "PENDING",
        academicPeriodName: "Periodo 1", subjectName: "Ciencias naturales", classroomName: "Grado 8",
        teacherFirstName: "Docente", teacherLastName: "Sintético", submissionStatus: nil, submittedAt: nil
    )])
}

#Preview("Dashboard · eventos") {
    StudentDashboardEventsSection(events: [StudentDashboardEvent(
        id: "preview-event", title: "Evento de prueba", description: "Evento sintético",
        startsAt: "2026-03-18T09:00:00Z", endsAt: "2026-03-18T10:00:00Z",
        location: "Aula 204", audiences: []
    )])
}

#Preview("Dashboard · calificaciones") {
    StudentDashboardGradesSection(grades: [StudentDashboardGrade(
        score: "4.5", maxScore: "5.0", weight: nil, assessmentName: "Actividad de prueba",
        periodName: "Periodo 1", subjectName: "Ciencias naturales", classroomName: "Grado 8",
        createdAt: "2026-03-10T09:00:00Z"
    )])
}
#endif
