import AppIntents
import Foundation

/// Where the Live Activity's buttons land. The app sets `handler` when it
/// starts; the widget extension compiles this too, but the system runs a
/// `LiveActivityIntent` in the app's process, so only the app's copy is used.
@MainActor
enum LiveWalkControl {
    static var handler: ((WatchMessage.Command) -> Void)?

    static func handle(_ command: WatchMessage.Command) {
        handler?(command)
    }
}

/// Pause from the lock screen or the Dynamic Island, without opening the app.
struct PauseWalkIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Pausar la caminata"

    init() {}

    func perform() async throws -> some IntentResult {
        await LiveWalkControl.handle(.pause)
        return .result()
    }
}

struct ResumeWalkIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Reanudar la caminata"

    init() {}

    func perform() async throws -> some IntentResult {
        await LiveWalkControl.handle(.resume)
        return .result()
    }
}
