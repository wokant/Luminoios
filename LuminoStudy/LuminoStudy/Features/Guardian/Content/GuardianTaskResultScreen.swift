import SwiftUI

struct GuardianTaskResultScreen: View {
    let taskID: String
    let load: @MainActor () async throws -> GuardianTaskResult
    @State private var result: GuardianTaskResult?
    @State private var failed = false
    @State private var retry = UUID()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let result {
                    Text(result.title).font(.title2.bold())
                    Text(result.subjectName).foregroundStyle(.secondary)
                    if let grade = result.submission?.grade {
                        LabeledContent("Calificación", value: "\(grade.score) / \(result.maxScore)")
                        Text("Retroalimentación").font(.headline)
                        Text(grade.feedback.flatMap { $0.isEmpty ? nil : $0 } ?? String(localized: "Sin retroalimentación"))
                    } else {
                        Text("guardian_grade_unavailable").foregroundStyle(.secondary)
                    }
                } else if failed {
                    GuardianAcademicError(title: "guardian_progress_error", message: "guardian_progress_error_message") {
                        retry = UUID()
                    }
                } else {
                    ProgressView()
                }
            }
            .padding(24)
            .frame(maxWidth: 560, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("Resultado de la tarea")
        .task(id: "\(taskID)|\(retry)") {
            result = nil
            failed = false
            do {
                let value = try await load()
                guard !Task.isCancelled, value.id == taskID else { return }
                result = value
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                failed = true
            }
        }
    }
}

#if DEBUG
#Preview("Guardian result · ES") {
    NavigationStack {
        GuardianTaskResultScreen(taskID: "preview-task") {
            GuardianTaskResult(
                id: "preview-task", title: "Proyecto de ejemplo", subjectName: "Matemáticas",
                status: "GRADED", maxScore: "5",
                submission: .init(grade: .init(score: "4", feedback: "Buen desarrollo del ejercicio."))
            )
        }
    }
    .environment(\.locale, Locale(identifier: "es"))
}

#Preview("Guardian result · EN · dark") {
    NavigationStack {
        GuardianTaskResultScreen(taskID: "preview-task") {
            GuardianTaskResult(
                id: "preview-task", title: "Sample project", subjectName: "Mathematics",
                status: "GRADED", maxScore: "5",
                submission: .init(grade: .init(score: "4", feedback: "Well developed exercise."))
            )
        }
    }
    .environment(\.locale, Locale(identifier: "en"))
    .preferredColorScheme(.dark)
}

#Preview("Guardian result · loading") {
    NavigationStack {
        GuardianTaskResultScreen(taskID: "preview-task") {
            try await Task.sleep(for: .seconds(60))
            throw CancellationError()
        }
    }
}

#Preview("Guardian result · error") {
    NavigationStack {
        GuardianTaskResultScreen(taskID: "preview-task") {
            throw HTTPClientError.invalidResponse
        }
    }
}

#Preview("Guardian result · grade unavailable") {
    NavigationStack {
        GuardianTaskResultScreen(taskID: "preview-task") {
            GuardianTaskResult(
                id: "preview-task", title: "Proyecto de ejemplo", subjectName: "Matemáticas",
                status: "SUBMITTED", maxScore: "5", submission: nil
            )
        }
    }
    .environment(\.locale, Locale(identifier: "es"))
}
#endif
