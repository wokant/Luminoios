//
//  LuminoStudyApp.swift
//  LuminoStudy
//
//  Created by Leonardo Mendez on 17/11/26.
//

import SwiftUI

@main
struct LuminoStudyApp: App {
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView()
                .task { await OfflinePersistenceRuntime.applicationStarted() }
                .onChange(of: scenePhase) { _, phase in
                    guard phase == .active else { return }
                    Task { await OfflinePersistenceRuntime.returnedToForeground() }
                }
        }
    }
}
