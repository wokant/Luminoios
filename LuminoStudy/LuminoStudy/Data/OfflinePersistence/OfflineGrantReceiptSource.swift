import Foundation

/// Supplies a grant already validated by the authorized online grant flow.
/// This interface does not issue grants or perform network requests.
nonisolated protocol OfflineGrantReceiptSource: Sendable {
    func receipt(
        for module: OfflineAcademicModule,
        filters: [String: String],
        matching hint: PortalContext
    ) async -> OfflineGrantReceipt?
}

extension OfflineGrantReceiptSource {
    func receipt(for module: OfflineAcademicModule, matching hint: PortalContext) async -> OfflineGrantReceipt? {
        await receipt(for: module, filters: [:], matching: hint)
    }
}

nonisolated struct NoOfflineGrantReceiptSource: OfflineGrantReceiptSource {
    func receipt(for module: OfflineAcademicModule, filters: [String: String], matching hint: PortalContext) async -> OfflineGrantReceipt? { nil }
}
