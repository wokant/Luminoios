import Combine
import Foundation

enum SessionEndingAction: Sendable {
    case logout
    case logoutAll
}

@MainActor
final class AppRouter: ObservableObject {
    @Published private(set) var route: AppRoute = .splash
    @Published private(set) var snapshot: AuthenticatedUserSnapshot?
    @Published private(set) var activeContext: PortalContext?
    @Published private(set) var contextGeneration = UUID()
    @Published private(set) var statusMessage: String?
    @Published private(set) var logoutFailureMessage: String?
    @Published private(set) var logoutFailureAction: SessionEndingAction?
    @Published private(set) var isOfflinePortal = false

    private let authenticationRepository: any AuthenticationRepository
    private let preferenceStore: any PortalContextPreferenceStore
    private var selectionTask: Task<Void, Never>?
    private var operationGeneration: UInt64 = 0

    var onLogoutRequested: (@MainActor () -> Void)?
    var onLogoutAllRequested: (@MainActor () -> Void)?
    var onSessionExpired: (@MainActor () -> Void)?
    var onOfflineContextInvalidated: (@MainActor () -> Void)?
    var onOfflineContextValidated: (@MainActor (PortalContext) async -> Void)?

    init(
        authenticationRepository: any AuthenticationRepository,
        preferenceStore: any PortalContextPreferenceStore = UserDefaultsPortalContextPreferenceStore()
    ) {
        self.authenticationRepository = authenticationRepository
        self.preferenceStore = preferenceStore
    }

    var availableInstitutions: [AuthorizedInstitutionContext] {
        guard let snapshot else { return [] }
        return AuthorizedPortalContexts.institutions(in: snapshot)
    }

    var selectedInstitution: AuthorizedInstitutionContext? {
        guard let schoolID = activeContext?.schoolID ?? selectedSchoolID,
              let snapshot else { return nil }
        return AuthorizedPortalContexts.institutions(in: snapshot).first { $0.id == schoolID }
    }

    var availableRoles: [MobileRole] {
        selectedInstitution?.roles ?? []
    }

    private var selectedSchoolID: String?

    func completeStartup(with snapshot: AuthenticatedUserSnapshot?) {
        guard let snapshot else {
            clearInMemoryContext()
            route = .login
            return
        }
        acceptAuthenticatedSnapshot(snapshot)
    }

    /// Enters read-only portal routing only after OfflinePersistenceRuntime has
    /// reconstructed this context from a verified device-bound grant.
    @discardableResult
    func completeOfflineStartup(_ verified: OfflineAuthorizedContext, matching hint: PortalContext) -> Bool {
        guard verified.userID == hint.profileID,
              verified.institutionID == hint.schoolID,
              verified.role == hint.role.rawValue,
              hint.role == .student,
              UUID(uuidString: verified.userID) != nil,
              UUID(uuidString: verified.institutionID) != nil,
              snapshot == nil else { return false }
        cancelPendingSelection()
        activeContext = hint
        selectedSchoolID = hint.schoolID
        isOfflinePortal = true
        statusMessage = nil
        contextGeneration = UUID()
        route = .portal
        return true
    }

    /// Revalidates the current session once connectivity returns. Temporary transport
    /// failures preserve only the already verified offline lease; authorization failures
    /// close and purge the local route before returning to login.
    @discardableResult
    func revalidateOfflineSessionAfterConnectivity() async -> Bool {
        guard route == .portal, let activeContext else { return false }
        guard isOfflinePortal else { return true }
        let selectedContext = activeContext
        let generation = contextGeneration
        do {
            guard let freshSnapshot = try await authenticationRepository.restoreSession() else {
                guard isCurrentOfflineContext(selectedContext, generation: generation) else { return false }
                onOfflineContextInvalidated?()
                authenticationDidChange(nil)
                return false
            }
            guard isCurrentOfflineContext(selectedContext, generation: generation) else { return false }
            guard freshSnapshot.profile.id == selectedContext.profileID,
                  AuthorizedPortalContexts.contains(selectedContext, in: freshSnapshot) else {
                onOfflineContextInvalidated?()
                authenticationDidChange(freshSnapshot)
                return false
            }
            snapshot = freshSnapshot
            selectedSchoolID = selectedContext.schoolID
            isOfflinePortal = false
            statusMessage = nil
            preferenceStore.save(selectedContext)
            await onOfflineContextValidated?(selectedContext)
            guard contextGeneration == generation,
                  activeContext == selectedContext,
                  !isOfflinePortal else { return false }
            return true
        } catch let error as AuthenticationError {
            guard isCurrentOfflineContext(selectedContext, generation: generation) else { return false }
            switch error {
            case .networkUnavailable, .timedOut, .server(statusCode: 500...599), .rateLimited:
                return false
            default:
                onOfflineContextInvalidated?()
                authenticationDidChange(nil)
                return false
            }
        } catch {
            guard isCurrentOfflineContext(selectedContext, generation: generation) else { return false }
            onOfflineContextInvalidated?()
            authenticationDidChange(nil)
            return false
        }
    }

    private func isCurrentOfflineContext(_ context: PortalContext, generation: UUID) -> Bool {
        contextGeneration == generation && activeContext == context && isOfflinePortal
    }

    func authenticationDidChange(_ snapshot: AuthenticatedUserSnapshot?) {
        guard let snapshot else {
            if let profileID = self.snapshot?.profile.id {
                preferenceStore.clear(profileID: profileID)
            }
            clearInMemoryContext()
            isOfflinePortal = false
            route = .login
            statusMessage = nil
            return
        }
        acceptAuthenticatedSnapshot(snapshot)
    }

    func showLogin() {
        cancelPendingSelection()
        clearInMemoryContext()
        route = .login
    }

    func showInstitutionSelection() {
        guard snapshot != nil else {
            route = .login
            return
        }
        cancelPendingSelection()
        onOfflineContextInvalidated?()
        invalidatePortalContext()
        selectedSchoolID = nil
        statusMessage = nil
        route = .institutionSelection
    }

    func showRoleSelection() {
        guard let activeContext, let snapshot,
              AuthorizedPortalContexts.contains(activeContext, in: snapshot) else {
            showInstitutionSelection()
            return
        }
        cancelPendingSelection()
        onOfflineContextInvalidated?()
        invalidatePortalContext()
        selectedSchoolID = activeContext.schoolID
        statusMessage = nil
        route = .roleSelection
    }

    func selectInstitution(_ schoolID: String) {
        guard availableInstitutions.contains(where: { $0.id == schoolID }) else {
            routeToAuthorizedOptions(message: "La institución seleccionada ya no está disponible.")
            return
        }
        beginSelection(message: nil)
        let generation = operationGeneration
        selectionTask = Task { [weak self] in
            await self?.verifyInstitution(schoolID, generation: generation)
        }
    }

    func selectRole(_ role: MobileRole) {
        guard let schoolID = selectedSchoolID,
              selectedInstitution?.roles.contains(role) == true else {
            routeToAuthorizedOptions(message: "El perfil seleccionado ya no está disponible.")
            return
        }
        beginSelection(message: nil)
        let generation = operationGeneration
        selectionTask = Task { [weak self] in
            await self?.verifyRole(role, schoolID: schoolID, generation: generation)
        }
    }

    func retryContextResolution() {
        guard snapshot != nil else {
            route = .login
            return
        }
        beginSelection(message: nil)
        let generation = operationGeneration
        selectionTask = Task { [weak self] in
            await self?.revalidateAndResolve(generation: generation)
        }
    }

    func logout() {
        cancelPendingSelection()
        clearLogoutFailure()
        onOfflineContextInvalidated?()
        route = .closingSession
        onLogoutRequested?()
    }

    func logoutAll() {
        cancelPendingSelection()
        clearLogoutFailure()
        onOfflineContextInvalidated?()
        route = .closingSession
        onLogoutAllRequested?()
    }

    func sessionExpiredFromPortal() {
        guard route == .portal else { return }
        onSessionExpired?()
        if route != .login {
            authenticationDidChange(nil)
        }
    }

    func sessionEndingFailed(message: String, action: SessionEndingAction) {
        guard snapshot != nil else {
            route = .login
            statusMessage = message
            return
        }
        logoutFailureMessage = message
        logoutFailureAction = action
        statusMessage = message
        if activeContext != nil {
            route = .portal
        }
    }

    func offlinePersistenceInvalidationFailed() {
        statusMessage = "La consulta sin conexión permanece deshabilitada por seguridad."
    }

    func retryFailedSessionEnding() {
        switch logoutFailureAction {
        case .logout: logout()
        case .logoutAll: logoutAll()
        case nil: break
        }
    }

    func dismissLogoutFailure() {
        clearLogoutFailure()
        statusMessage = nil
    }

    private func acceptAuthenticatedSnapshot(_ newSnapshot: AuthenticatedUserSnapshot) {
        if let activeContext, !AuthorizedPortalContexts.contains(activeContext, in: newSnapshot) {
            onOfflineContextInvalidated?()
        }
        if let currentProfileID = snapshot?.profile.id, currentProfileID != newSnapshot.profile.id {
            onOfflineContextInvalidated?()
        }
        cancelPendingSelection()
        invalidatePortalContext()
        snapshot = newSnapshot
        statusMessage = nil

        let savedContext = preferenceStore.load(profileID: newSnapshot.profile.id)
        if let savedContext, AuthorizedPortalContexts.contains(savedContext, in: newSnapshot) {
            selectedSchoolID = savedContext.schoolID
            activate(savedContext, persist: false)
            return
        }
        if savedContext != nil {
            preferenceStore.clear(profileID: newSnapshot.profile.id)
        }
        resolveAvailableOptions(for: newSnapshot)
    }

    private func resolveAvailableOptions(for snapshot: AuthenticatedUserSnapshot) {
        let institutions = AuthorizedPortalContexts.institutions(in: snapshot)
        guard !institutions.isEmpty else {
            selectedSchoolID = nil
            route = .noAuthorizedContext
            statusMessage = "Tu cuenta no tiene una institución y un perfil móvil vigentes."
            return
        }
        guard institutions.count == 1, let institution = institutions.first else {
            selectedSchoolID = nil
            route = .institutionSelection
            statusMessage = nil
            return
        }
        selectedSchoolID = institution.id
        guard institution.roles.count == 1, let role = institution.roles.first else {
            route = .roleSelection
            statusMessage = nil
            return
        }
        activate(PortalContext(profileID: snapshot.profile.id, schoolID: institution.id, role: role))
    }

    private func verifyInstitution(_ schoolID: String, generation: UInt64) async {
        do {
            let freshSnapshot = try await authenticationRepository.revalidateAuthorizedContext()
            guard operationGeneration == generation, !Task.isCancelled else { return }
            snapshot = freshSnapshot
            guard let institution = AuthorizedPortalContexts.institutions(in: freshSnapshot)
                .first(where: { $0.id == schoolID }) else {
                preferenceStore.clear(profileID: freshSnapshot.profile.id)
                resolveAvailableOptions(for: freshSnapshot)
                statusMessage = "La institución ya no está activa o vinculada a tu cuenta."
                return
            }
            selectedSchoolID = institution.id
            if institution.roles.count == 1, let role = institution.roles.first {
                activate(PortalContext(profileID: freshSnapshot.profile.id, schoolID: institution.id, role: role))
            } else {
                route = .roleSelection
            }
        } catch {
            handleSelectionError(error, generation: generation)
        }
    }

    private func verifyRole(_ role: MobileRole, schoolID: String, generation: UInt64) async {
        do {
            let freshSnapshot = try await authenticationRepository.revalidateAuthorizedContext()
            guard operationGeneration == generation, !Task.isCancelled else { return }
            snapshot = freshSnapshot
            guard let institution = AuthorizedPortalContexts.institutions(in: freshSnapshot)
                    .first(where: { $0.id == schoolID }),
                  institution.roles.contains(role) else {
                preferenceStore.clear(profileID: freshSnapshot.profile.id)
                resolveAvailableOptions(for: freshSnapshot)
                statusMessage = "El perfil ya no está asignado a esta institución."
                return
            }
            activate(PortalContext(profileID: freshSnapshot.profile.id, schoolID: schoolID, role: role))
        } catch {
            handleSelectionError(error, generation: generation)
        }
    }

    private func revalidateAndResolve(generation: UInt64) async {
        do {
            let freshSnapshot = try await authenticationRepository.revalidateAuthorizedContext()
            guard operationGeneration == generation, !Task.isCancelled else { return }
            snapshot = freshSnapshot
            resolveAvailableOptions(for: freshSnapshot)
        } catch {
            handleSelectionError(error, generation: generation)
        }
    }

    private func handleSelectionError(_ error: Error, generation: UInt64) {
        guard operationGeneration == generation else { return }
        if error is CancellationError || (error as? AuthenticationError) == .cancelled
            || (error as? AuthenticationError) == .sessionSuperseded {
            return
        }
        if let authenticationError = error as? AuthenticationError {
            switch authenticationError {
            case .sessionExpired, .unauthorized, .noActiveSession:
                clearInMemoryContext()
                route = .login
                statusMessage = authenticationError.localizedDescription
                onSessionExpired?()
            case .contextNotAuthorized:
                clearInMemoryContext(keepSnapshot: true)
                route = .noAuthorizedContext
                statusMessage = authenticationError.localizedDescription
            default:
                route = .contextError
                statusMessage = authenticationError.localizedDescription
            }
        } else {
            route = .contextError
            statusMessage = AuthenticationError.networkUnavailable.localizedDescription
        }
    }

    private func routeToAuthorizedOptions(message: String) {
        guard let snapshot else {
            route = .login
            return
        }
        cancelPendingSelection()
        onOfflineContextInvalidated?()
        invalidatePortalContext()
        resolveAvailableOptions(for: snapshot)
        statusMessage = message
    }

    private func beginSelection(message: String?) {
        cancelPendingSelection()
        onOfflineContextInvalidated?()
        invalidatePortalContext()
        route = .verifyingContext
        statusMessage = message
    }

    private func activate(_ context: PortalContext, persist: Bool = true) {
        guard let snapshot, AuthorizedPortalContexts.contains(context, in: snapshot) else {
            routeToAuthorizedOptions(message: "El contexto cambió. Elige una opción que siga autorizada.")
            return
        }
        selectedSchoolID = context.schoolID
        activeContext = context
        isOfflinePortal = false
        if persist { preferenceStore.save(context) }
        route = .portal
        statusMessage = nil
        contextGeneration = UUID()
        if let onOfflineContextValidated {
            Task { await onOfflineContextValidated(context) }
        }
    }

    private func cancelPendingSelection() {
        selectionTask?.cancel()
        selectionTask = nil
        operationGeneration &+= 1
    }

    private func invalidatePortalContext() {
        activeContext = nil
        contextGeneration = UUID()
    }

    private func clearInMemoryContext(keepSnapshot: Bool = false) {
        cancelPendingSelection()
        onOfflineContextInvalidated?()
        invalidatePortalContext()
        selectedSchoolID = nil
        isOfflinePortal = false
        if !keepSnapshot { snapshot = nil }
        clearLogoutFailure()
    }

    private func clearLogoutFailure() {
        logoutFailureMessage = nil
        logoutFailureAction = nil
    }
}
