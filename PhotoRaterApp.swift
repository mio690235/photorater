import SwiftUI

@main
struct PhotoRaterApp: App {
    @StateObject private var library = PhotoLibrary()
    @StateObject private var store = RatingStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(library)
                .environmentObject(store)
                .preferredColorScheme(.dark)
        }
    }
}