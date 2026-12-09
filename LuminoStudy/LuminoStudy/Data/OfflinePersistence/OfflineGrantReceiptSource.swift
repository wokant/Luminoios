import Foundation

/// Supplies a grant already validated by the authorized online grant flow.
/// This interface does not issue grants or perform network requests.
nonisolated protocol OfflineGrantReceiptSource: Sendable {
    func receipt(for module: OfflineAcademicModule, matching hint: PortalContext) async -> OfflineGrantReceipt?
}

nonisolated struct NoOfflineGrantReceiptSource: OfflineGrantReceiptSource {
    func receipt(for module: OfflineAcademicModule, matching hint: PortalContext) async -> OfflineGrantReceipt? { nil }
}
