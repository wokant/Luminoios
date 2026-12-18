import SwiftUI

private struct PublishedReportsRepositoryKey: EnvironmentKey {
    static let defaultValue: (any PublishedReportsRepository)? = nil
}

extension EnvironmentValues {
    var publishedReportsRepository: (any PublishedReportsRepository)? {
        get { self[PublishedReportsRepositoryKey.self] }
        set { self[PublishedReportsRepositoryKey.self] = newValue }
    }
}

private func reportText(_ spanish: String, _ english: String, locale: Locale) -> String {
    locale.identifier.lowercased().hasPrefix("en") ? english : spanish
}

struct PublishedReportsScreen: View {
    let schoolID: String
    let userID: String
    let audience: PublishedReportAudience

    var body: some View {
        PublishedReportsContent(schoolID: schoolID, userID: userID, audience: audience)
            .id("\(userID)|\(schoolID)|\(audience)")
    }
}

private struct PublishedReportsContent: View {
    @Environment(\.publishedReportsRepository) private var repository
    @Environment(\.locale) private var locale
    let schoolID: String
    let userID: String
    let audience: PublishedReportAudience
    @State private var items: [PublishedReportSummary] = []
    @State private var enrollments: [GuardianEnrollmentReference] = []
    @State private var nextPage: Int?
    @State private var loading = true
    @State private var failed = false

    private var scope: String { "\(userID)|\(schoolID)|\(audience)" }
    private func text(_ es: String, _ en: String) -> String { reportText(es, en, locale: locale) }

    var body: some View {
        List {
            if loading { ProgressView() }
            else if failed {
                Text(text("No se pudieron cargar los boletines.", "Reports could not be loaded."))
                Button(text("Reintentar", "Retry")) { Task { await load(page: 1) } }
            } else {
                if items.isEmpty { Text(text("Sin boletines publicados", "No published reports")) }
                ForEach(items) { item in
                    NavigationLink {
                        PublishedReportDetailScreen(schoolID: schoolID, audience: audience, id: item.id)
                    } label: {
                        VStack(alignment: .leading) {
                            Text(item.period.name).font(.headline)
                            Text("\(item.academicYear.name) · \(text("Versión", "Version")) \(item.version)")
                        }
                    }
                }
                if let nextPage {
                    Button(text("Cargar más", "Load more")) { Task { await load(page: nextPage) } }
                }
                if case .guardian = audience {
                    ForEach(enrollments.filter { $0.status == "ACTIVE" }) { enrollment in
                        NavigationLink {
                            GuardianDocumentsScreen(schoolID: schoolID, enrollmentID: enrollment.id)
                        } label: {
                            Text("\(text("Documentos", "Documents")) · \(enrollment.academicYear.name)")
                        }
                    }
                }
            }
        }
        .navigationTitle(text("Boletines publicados", "Published reports"))
        .task(id: scope) {
            items = []; enrollments = []; nextPage = nil
            await load(page: 1)
        }
    }

    @MainActor private func load(page: Int) async {
        guard let repository, !schoolID.isEmpty, !userID.isEmpty else { failed = true; loading = false; return }
        loading = true; failed = false
        do {
            let result = try await repository.reports(schoolID: schoolID, audience: audience, page: page)
            if case let .guardian(studentID) = audience {
                guard result.items.allSatisfy({ $0.student.id == studentID }) else { throw HTTPClientError.invalidResponse }
                if page == 1 {
                    let references = try await repository.enrollments(schoolID: schoolID, studentID: studentID)
                    try Task.checkCancellation()
                    enrollments = references
                }
            }
            try Task.checkCancellation()
            if page == 1 { items = result.items } else { items += result.items }
            nextPage = result.page < result.pages ? result.page + 1 : nil
            loading = false
        } catch {
            if !Task.isCancelled { failed = true; loading = false }
        }
    }
}

private struct PublishedReportDetailScreen: View {
    @Environment(\.publishedReportsRepository) private var repository
    @Environment(\.locale) private var locale
    let schoolID: String
    let audience: PublishedReportAudience
    let id: String
    @State private var detail: PublishedReportDetail?
    @State private var failed = false
    @State private var retry = 0

    var body: some View {
        List {
            if let detail {
                Section("\(detail.content.period.name) · \(detail.version)") {
                    NavigationLink {
                        PrivateReportViewer(schoolID: schoolID, resource: .report(audience, id))
                    } label: {
                        Text(locale.identifier.hasPrefix("en") ? "Open private PDF" : "Abrir PDF privado")
                    }
                    Text(detail.content.academicYear.name)
                    ForEach(Array(detail.content.subjects.enumerated()), id: \.offset) { _, subject in
                        HStack { Text(subject.subject.name); Spacer(); Text(subject.average) }
                    }
                }
            } else if failed {
                Text(locale.identifier.hasPrefix("en") ? "Report unavailable" : "Boletín no disponible")
                Button(locale.identifier.hasPrefix("en") ? "Retry" : "Reintentar") { retry += 1 }
            } else { ProgressView() }
        }
        .task(id: "\(schoolID)|\(id)|\(audience)|\(retry)") {
            detail = nil; failed = false
            do {
                guard let repository else { throw HTTPClientError.invalidResponse }
                let result = try await repository.detail(schoolID: schoolID, audience: audience, id: id)
                guard result.id == id else { throw HTTPClientError.invalidResponse }
                if case let .guardian(studentID) = audience, result.content.student.id != studentID { throw HTTPClientError.invalidResponse }
                try Task.checkCancellation()
                detail = result
            } catch { if !Task.isCancelled { failed = true } }
        }
    }
}

private struct GuardianDocumentsScreen: View {
    @Environment(\.publishedReportsRepository) private var repository
    @Environment(\.locale) private var locale
    let schoolID: String
    let enrollmentID: String
    @State private var items: [GuardianDocument] = []
    @State private var nextPage: Int?
    @State private var failed = false
    @State private var loading = true

    var body: some View {
        List {
            if loading { ProgressView() }
            else if failed {
                Text(locale.identifier.hasPrefix("en") ? "Documents unavailable" : "Documentos no disponibles")
                Button(locale.identifier.hasPrefix("en") ? "Retry" : "Reintentar") { Task { await load(1) } }
            }
            else {
                if items.isEmpty { Text(locale.identifier.hasPrefix("en") ? "No available documents" : "Sin documentos disponibles") }
                ForEach(items) { item in
                    NavigationLink {
                        GuardianDocumentHistoryScreen(schoolID: schoolID, documentID: item.id)
                    } label: {
                        Text(item.requirementAssignment?.frozenName ?? item.requirement?.name ?? "Documento")
                    }
                }
                if let nextPage { Button(locale.identifier.hasPrefix("en") ? "Load more" : "Cargar más") { Task { await load(nextPage) } } }
            }
        }
        .task(id: "\(schoolID)|\(enrollmentID)") { await load(1) }
    }

    @MainActor private func load(_ page: Int) async {
        loading = true; failed = false
        do {
            guard let repository else { throw HTTPClientError.invalidResponse }
            let result = try await repository.documents(schoolID: schoolID, enrollmentID: enrollmentID, page: page)
            try Task.checkCancellation()
            if page == 1 { items = result.items } else { items += result.items }
            nextPage = result.nextPage; loading = false
        } catch { if !Task.isCancelled { failed = true; loading = false } }
    }
}

private struct GuardianDocumentHistoryScreen: View {
    @Environment(\.publishedReportsRepository) private var repository
    @Environment(\.locale) private var locale
    let schoolID: String
    let documentID: String
    @State private var versions: [GuardianDocumentVersion] = []
    @State private var failed = false
    @State private var loading = true
    @State private var nextPage: Int?

    var body: some View {
        List {
            if loading { ProgressView() }
            else if failed {
                Text(locale.identifier.hasPrefix("en") ? "Documents unavailable" : "Documentos no disponibles")
                Button(locale.identifier.hasPrefix("en") ? "Retry" : "Reintentar") { Task { await load(1) } }
            }
            else {
                ForEach(versions) { version in
                    VStack(alignment: .leading) {
                        Text("\(locale.identifier.hasPrefix("en") ? "Version" : "Versión") \(version.version)")
                        Text(version.declaredMime).font(.caption)
                        Text("\(version.reviewState) · \(version.securityState) · \(version.availability)").font(.caption)
                        if version.reviewState == "APPROVED", version.securityState == "CLEAN",
                           version.availability == "AVAILABLE", ["image/jpeg", "image/png"].contains(version.declaredMime.lowercased()) {
                            NavigationLink {
                                PrivateReportViewer(schoolID: schoolID, resource: .document(documentID, version.id))
                            } label: {
                                Text(locale.identifier.hasPrefix("en") ? "Open image" : "Abrir imagen")
                            }
                        }
                    }
                }
                if let nextPage { Button(locale.identifier.hasPrefix("en") ? "Load more" : "Cargar más") { Task { await load(nextPage) } } }
            }
        }
        .task(id: "\(schoolID)|\(documentID)") { await load(1) }
    }

    @MainActor private func load(_ page: Int) async {
        loading = true; failed = false
        do {
            guard let repository else { throw HTTPClientError.invalidResponse }
            let result = try await repository.documentHistory(schoolID: schoolID, documentID: documentID, page: page)
            try Task.checkCancellation()
            if page == 1 { versions = result.versions } else { versions += result.versions }
            nextPage = result.nextPage; loading = false
        } catch { if !Task.isCancelled { failed = true; loading = false } }
    }
}
