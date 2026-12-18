import Combine
import SwiftUI

private struct MessagingRepositoryKey: EnvironmentKey {
    static let defaultValue: (any MessagingRepository)? = nil
}
extension EnvironmentValues {
    var messagingRepository: (any MessagingRepository)? {
        get { self[MessagingRepositoryKey.self] }
        set { self[MessagingRepositoryKey.self] = newValue }
    }
}

@MainActor final class MessagingModel: ObservableObject {
    @Published var conversations: [ConversationSummary] = []
    @Published var detail: ConversationDetail?
    @Published var recipients: [MessagePerson] = []
    @Published var busy = false
    @Published var failed = false
    @Published var uncertain = false
    @Published var hasNext = false
    private var page = 1
    private var task: Task<Void, Never>?
    let repo: any MessagingRepository
    let role: MessagingRole
    let school: String
    let student: String?
    init(repo: any MessagingRepository, role: MessagingRole, school: String, student: String?) {
        self.repo = repo; self.role = role; self.school = school; self.student = student
    }
    func cancel() { task?.cancel(); task = nil; busy = false }
    private func run(_ operation: @escaping @MainActor () async throws -> Void) {
        guard !busy else { return }
        busy = true; failed = false
        task = Task {
            defer { if !Task.isCancelled { busy = false } }
            do { try await operation() }
            catch { if !Task.isCancelled { failed = true } }
        }
    }
    func list(next: Bool = false, archived: Bool = false) {
        run {
            let target = next ? self.page + 1 : 1
            let result = try await self.repo.list(role: self.role, school: self.school, student: self.student, page: target, archived: archived)
            try Task.checkCancellation()
            self.conversations = next ? self.conversations + result.items : result.items
            self.page = target; self.hasNext = result.hasNext == true
        }
    }
    func open(_ id: String) {
        run {
            let result = try await self.repo.detail(role: self.role, school: self.school, id: id)
            try Task.checkCancellation()
            self.detail = result; self.uncertain = false
        }
    }
    func loadRecipients() {
        run {
            let result = try await self.repo.recipients(role: self.role, school: self.school, student: self.student)
            try Task.checkCancellation()
            self.recipients = result
        }
    }
    func create(_ recipient: String, subject: String) {
        run {
            do {
                let result = try await self.repo.create(role: self.role, school: self.school, student: self.student,
                    recipient: recipient, subject: subject.isEmpty ? nil : subject)
                try Task.checkCancellation()
                self.detail = result
            } catch {
                try Task.checkCancellation()
                self.uncertain = true
                let result = try await self.repo.list(role: self.role, school: self.school, student: self.student, page: 1, archived: false)
                try Task.checkCancellation()
                self.conversations = result.items
            }
        }
    }
    func send(_ body: String) {
        guard let id = detail?.id, !uncertain else { return }
        run {
            do {
                try await self.repo.send(role: self.role, school: self.school, id: id, body: body, key: UUID().uuidString)
                try Task.checkCancellation()
                self.detail = try await self.repo.detail(role: self.role, school: self.school, id: id)
            } catch {
                try Task.checkCancellation()
                self.uncertain = true
                let result = try await self.repo.detail(role: self.role, school: self.school, id: id)
                try Task.checkCancellation()
                self.detail = result
            }
        }
    }
    func archive(_ id: String, archived: Bool) {
        guard role == .teacher else { return }
        run {
            try await self.repo.archive(school: self.school, id: id, archived: archived)
            try Task.checkCancellation()
            self.detail = nil
            let result = try await self.repo.list(role: self.role, school: self.school, student: self.student, page: 1, archived: !archived)
            try Task.checkCancellation()
            self.conversations = result.items
        }
    }
}

struct MessagingScreen: View {
    @Environment(\.messagingRepository) private var repository
    let role: MessagingRole
    let school: String
    let user: String
    var student: String? = nil
    var body: some View {
        if let repository, !school.isEmpty, !user.isEmpty {
            MessagingContent(repo: repository, role: role, school: school, student: student)
                .id("\(user)|\(school)|\(role.rawValue)|\(student ?? "")")
        } else {
            Text("Se requiere una sesión en línea.")
        }
    }
}

private struct MessagingContent: View {
    @StateObject private var model: MessagingModel
    @Environment(\.locale) private var locale
    @State private var draft = ""
    @State private var subject = ""
    @State private var composing = false
    @State private var archived = false
    let role: MessagingRole
    init(repo: any MessagingRepository, role: MessagingRole, school: String, student: String?) {
        self.role = role
        _model = StateObject(wrappedValue: MessagingModel(repo: repo, role: role, school: school, student: student))
    }
    private func t(_ es: String, _ en: String) -> String { locale.identifier.lowercased().hasPrefix("en") ? en : es }
    var body: some View {
        List {
            if model.busy { ProgressView() }
            if model.failed { Text(t("No se pudo completar la solicitud.", "Request could not be completed.")) }
            if model.uncertain {
                Text(t("Comprueba la conversación antes de volver a enviar o crear.", "Check the conversation before sending or creating again."))
                Button(t("Entendido", "Understood")) { model.uncertain = false; draft = "" }
            }
            if let detail = model.detail {
                Button(t("Conversaciones", "Conversations")) { model.detail = nil; draft = ""; model.uncertain = false; model.list(archived: archived) }
                ForEach(detail.messages) { message in
                    VStack(alignment: .leading) {
                        Text(message.mine ? t("Tú", "You") : t("Recibido", "Received")).font(.caption)
                        Text(message.body)
                    }
                }
                TextField(t("Mensaje", "Message"), text: $draft, axis: .vertical)
                Button(t("Enviar", "Send")) {
                    let text = draft
                    draft = ""
                    model.send(text)
                }.disabled(model.busy || model.uncertain || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || draft.count > 5000)
                if role == .teacher {
                    Button(t("Cambiar archivo", "Toggle archive")) { model.archive(detail.id, archived: !archived) }.disabled(model.busy)
                }
            } else if composing {
                TextField(t("Asunto opcional", "Optional subject"), text: $subject)
                ForEach(model.recipients) { person in
                    Button(person.name) {
                        composing = false
                        let title = String(subject.prefix(180)); subject = ""
                        model.create(person.id, subject: title)
                    }.disabled(model.busy || model.uncertain)
                }
                Button(t("Cancelar", "Cancel")) { composing = false; model.list(archived: archived) }
            } else {
                if role == .teacher {
                    Toggle(t("Archivadas", "Archived"), isOn: $archived)
                        .onChange(of: archived) { _, value in model.list(archived: value) }
                }
                if role != .student {
                    Button(t("Nueva conversación", "New conversation")) { composing = true; model.loadRecipients() }
                        .disabled(model.busy || model.uncertain)
                }
                if model.conversations.isEmpty && !model.busy {
                    Text(t("Sin conversaciones", "No conversations"))
                }
                ForEach(model.conversations) { conversation in
                    Button {
                        model.open(conversation.id)
                    } label: {
                        HStack {
                            Text(conversation.subject ?? conversation.participants.map(\.name).joined(separator: ", "))
                            if conversation.unread { Image(systemName: "circle.fill").accessibilityLabel(t("Sin leer", "Unread")) }
                        }
                    }.disabled(model.busy)
                }
                if model.hasNext { Button(t("Más", "More")) { model.list(next: true, archived: archived) }.disabled(model.busy) }
                Button(t("Actualizar", "Refresh")) { model.list(archived: archived) }.disabled(model.busy)
            }
        }
        .navigationTitle(t("Mensajes", "Messages"))
        .onAppear { if model.detail == nil && model.conversations.isEmpty { model.list() } }
        .onDisappear { model.cancel() }
    }
}

#if DEBUG
private struct MessagingPreviewRepository: MessagingRepository {
    func list(role: MessagingRole, school: String, student: String?, page: Int, archived: Bool) async throws -> ConversationPage {
        ConversationPage(items: [ConversationSummary(id: "preview", subject: "Synthetic conversation",
            participants: [], unread: true)], hasNext: false)
    }
    func detail(role: MessagingRole, school: String, id: String) async throws -> ConversationDetail {
        ConversationDetail(id: id, subject: "Synthetic conversation", messages: [])
    }
    func recipients(role: MessagingRole, school: String, student: String?) async throws -> [MessagePerson] { [] }
    func create(role: MessagingRole, school: String, student: String?, recipient: String, subject: String?) async throws -> ConversationDetail {
        try await detail(role: role, school: school, id: "preview")
    }
    func send(role: MessagingRole, school: String, id: String, body: String, key: String) async throws {}
    func archive(school: String, id: String, archived: Bool) async throws {}
}

#Preview {
    NavigationStack {
        MessagingScreen(role: .teacher, school: "synthetic-school", user: "synthetic-user")
            .environment(\.messagingRepository, MessagingPreviewRepository())
    }
}
#endif
