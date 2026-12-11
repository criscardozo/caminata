// ActivityKit has not marked Activity as Sendable, though Apple documents it as
// safe to use from any thread; this keeps the update and end calls quiet.
@preconcurrency import ActivityKit
import Foundation

/// The Live Activity on the lock screen and in the Dynamic Island.
///
/// The clock runs by itself on the lock screen, so the activity is only
/// updated when something it shows has moved on: on pause and resume at once,
/// otherwise at most every `minimumInterval` for the distance and pace. That
/// keeps well inside the update budget iOS gives an app in the background.
///
/// Every update carries a stale date a few minutes ahead, refreshed while the
/// app is alive. If the app dies mid-walk the lock screen says so, instead of
/// running a clock for a walk nothing is recording.
@MainActor
final class WalkLiveActivity {
    static let minimumInterval: TimeInterval = 15
    static let staleAfter: TimeInterval = 5 * 60
    /// Well inside `staleAfter`, so a walk paused for an hour never goes stale
    /// while the app is still there to say it is fine.
    static let keepAliveInterval: TimeInterval = 2 * 60

    private var activity: Activity<WalkActivityAttributes>?
    private var lastSent: LiveWalkState?
    private var lastSentAt: Date = .distantPast

    init() {
        // An activity from before a relaunch is still on the lock screen; pick
        // it up rather than starting a second one beside it.
        activity = Activity<WalkActivityAttributes>.activities.first
    }

    func publish(_ state: LiveWalkState?, startedAt: Date?) {
        guard let state, let startedAt else {
            end()
            return
        }

        guard let activity else {
            start(state, startedAt: startedAt)
            return
        }

        let now = Date()
        let sinceLast = now.timeIntervalSince(lastSentAt)
        let pauseChanged = lastSent?.isPaused != state.isPaused
        let changed = state != lastSent && sinceLast >= Self.minimumInterval
        let keepAlive = sinceLast >= Self.keepAliveInterval
        guard pauseChanged || changed || keepAlive else { return }

        lastSent = state
        lastSentAt = now
        let content = ActivityContent(state: state, staleDate: now.addingTimeInterval(Self.staleAfter))
        Task { await activity.update(content) }
    }

    private func start(_ state: LiveWalkState, startedAt: Date) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        do {
            activity = try Activity.request(
                attributes: WalkActivityAttributes(startedAt: startedAt),
                content: ActivityContent(state: state, staleDate: Date().addingTimeInterval(Self.staleAfter)),
                pushType: nil
            )
            lastSent = state
            lastSentAt = Date()
        } catch {
            // The walk records the same without it; the lock screen is a
            // convenience, not a requirement.
        }
    }

    private func end() {
        let ending = Activity<WalkActivityAttributes>.activities
        activity = nil
        lastSent = nil
        guard !ending.isEmpty else { return }
        Task {
            for activity in ending {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
    }
}
