import Combine
import SwiftUI
import UIKit
import XCTest
@testable import LuminoStudy

@MainActor
final class StudentTasksRenderTests: XCTestCase {
    func testLocalizedResults() async throws {
        for (language, scheme) in [("es", ColorScheme.light), ("en", ColorScheme.dark)] {
            let model = StudentTasksViewModel(repository: RenderStudentTasksRepository(language: language))
            let scope = StudentTasksScope(profileID: "sample", schoolID: "sample", generation: UUID())
            model.load(scope, online: true)
            for _ in 0..<200 {
                if case .list = model.state { break }
                try await Task.sleep(for: .milliseconds(5))
            }
            let view = NavigationStack {
                StudentTaskDetailView(model: model, scope: scope, taskID: "sample", online: true)
            }
            .environment(\.locale, Locale(identifier: language))
            .environment(\.colorScheme, scheme)
            let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
            let previous = scene.windows.first(where: \.isKeyWindow)
            let window = UIWindow(windowScene: scene)
            window.rootViewController = UIHostingController(rootView: view)
            window.overrideUserInterfaceStyle = scheme == .dark ? .dark : .light
            window.makeKeyAndVisible()
            try await Task.sleep(for: .seconds(2))
            let image = UIGraphicsImageRenderer(bounds: window.bounds).image { context in
                window.layer.render(in: context.cgContext)
            }
            window.isHidden = true
            previous?.makeKeyAndVisible()
            let attachment = XCTAttachment(image: image)
            attachment.name = "student-results-\(language)-\(scheme == .dark ? "dark" : "light")"
            attachment.lifetime = .keepAlways
            add(attachment)
        }
    }

    func testLocalizedTaskList() async throws {
        for (language, scheme) in [("es", ColorScheme.light), ("en", ColorScheme.dark)] {
            let repository = RenderStudentTasksRepository(language: language)
            let model = StudentTasksViewModel(repository: repository)
            let scope = StudentTasksScope(profileID: "sample", schoolID: "sample", generation: UUID())
            model.load(scope, online: true)
            for await state in model.$state.values {
                if case .list = state { break }
                if case .error = state { XCTFail("Unexpected render state"); return }
            }
            let view = StudentTasksView(viewModel: model, scope: scope, online: true)
                .environment(\.locale, Locale(identifier: language))
                .environment(\.colorScheme, scheme)
            let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
            let previous = scene.windows.first(where: \.isKeyWindow)
            let window = UIWindow(windowScene: scene)
            window.rootViewController = UIHostingController(rootView: view)
            window.overrideUserInterfaceStyle = scheme == .dark ? .dark : .light
            window.makeKeyAndVisible()
            try await Task.sleep(for: .seconds(2))
            let image = UIGraphicsImageRenderer(bounds: window.bounds).image { context in
                window.layer.render(in: context.cgContext)
            }
            window.isHidden = true
            previous?.makeKeyAndVisible()
            let attachment = XCTAttachment(image: image)
            attachment.name = "student-tasks-\(language)-\(scheme == .dark ? "dark" : "light")"
            attachment.lifetime = .keepAlways
            add(attachment)
        }
    }
}

private struct RenderStudentTasksRepository: StudentTasksRepository {
    let language: String
    func detail(schoolID: String, yearID: String, taskID: String) async throws -> StudentTaskDetail {
        StudentTaskDetail(id: taskID, title: language == "en" ? "Sample activity" : "Actividad de ejemplo",
            description: language == "en" ? "Sample instructions" : "Instrucciones de ejemplo",
            dueAt: nil, subjectName: language == "en" ? "Mathematics" : "Matemáticas", status: "GRADED", periodClosed: false)
    }
    func result(schoolID: String, yearID: String, taskID: String) async throws -> StudentTaskResult {
        StudentTaskResult(id: taskID, status: "GRADED", submission: .init(
            content: language == "en" ? "Sample answer" : "Respuesta de ejemplo",
            submittedAt: "2026-01-01T12:00:00.000Z", grade: .init(score: "4.0", feedback: nil)))
    }
    func years(schoolID: String) async throws -> [StudentTaskYear] {
        [StudentTaskYear(id: "sample", name: language == "en" ? "Sample year" : "Año de ejemplo", isCurrent: true)]
    }
    func list(schoolID: String, yearID: String) async throws -> [StudentTaskSummary] {
        [StudentTaskSummary(id: "sample", title: language == "en" ? "Sample activity" : "Actividad de ejemplo",
            dueAt: nil, subjectName: language == "en" ? "Mathematics" : "Matemáticas", status: "PENDING")]
    }
}
