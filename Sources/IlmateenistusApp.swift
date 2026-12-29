import SwiftUI

@main
struct IlmateenistusApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
                .task { await DiskCache.images.pruneExpired() }
        }
    }
}
