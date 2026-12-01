import SwiftUI

@main
struct ScoringApp: App {
    @State private var store = SessionStore()

    var body: some Scene {
        WindowGroup {
            HomeView()
                .environment(store)
        }
    }
}
