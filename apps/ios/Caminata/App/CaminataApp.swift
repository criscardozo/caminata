import GoogleSignIn
import SwiftUI

@main
struct CaminataApp: App {
    /// Made once, here, rather than as `@State` inside a view: a view can be
    /// rebuilt, and each extra model would claim the watch session and the
    /// Live Activity's buttons for itself.
    @State private var model: TrackingViewModel

    init() {
        FirebaseBootstrap.configureIfPossible()
        _model = State(initialValue: TrackingViewModel())
    }

    var body: some Scene {
        WindowGroup {
            TrackingView(model: model)
                .onOpenURL { GIDSignIn.sharedInstance.handle($0) }
                .task {
                    guard FirebaseBootstrap.isConfigured,
                          GIDSignIn.sharedInstance.hasPreviousSignIn() else { return }
                    _ = try? await GIDSignIn.sharedInstance.restorePreviousSignIn()
                }
        }
    }
}
