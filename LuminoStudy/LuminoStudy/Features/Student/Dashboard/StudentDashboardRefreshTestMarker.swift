import SwiftUI
import Foundation

#if DEBUG
enum StudentDashboardRefreshTestMarker {
    static func recordIfEnabled(stage: String) async {
        let process = ProcessInfo.processInfo
        guard process.arguments.contains("--lumino-test-refresh-handler-marker"),
              ["handler", "view-model", "repository"].contains(stage),
              let endpoint = process.environment["LUMINO_MOBILE_TEST_REFRESH_HANDLER_URL"],
              let url = URL(string: endpoint), url.scheme == "http", url.host == "127.0.0.1" else {
            return
        }
        var components = URLComponents()
        components.scheme = "http"
        components.host = "127.0.0.1"
        components.port = url.port
        components.path = "/refresh-\(stage)"
        guard let markerURL = components.url else { return }
        var request = URLRequest(url: markerURL)
        request.httpMethod = "POST"
        request.timeoutInterval = 2
        _ = try? await URLSession.shared.data(for: request)
    }
}
#endif
