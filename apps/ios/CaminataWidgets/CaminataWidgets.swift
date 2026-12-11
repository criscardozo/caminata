import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

@main
struct CaminataWidgets: WidgetBundle {
    var body: some Widget {
        WalkActivityWidget()
    }
}

/// The walk in progress, on the lock screen and in the Dynamic Island.
struct WalkActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WalkActivityAttributes.self) { context in
            LockScreenWalk(state: context.state, isStale: context.isStale)
                .padding(16)
                .activityBackgroundTint(nil)
        } dynamicIsland: { context in
            let state = context.state
            let colour = Color(hex: state.routeColor)

            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Figure(label: "Distancia", value: LiveFormat.distance(state.distance))
                        .padding(.leading, 6)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    WalkClock(state: state)
                        .font(.system(.title, design: .rounded).weight(.bold))
                        .foregroundStyle(state.isPaused ? .orange : .white)
                        .frame(maxWidth: 140, alignment: .trailing)
                        .multilineTextAlignment(.trailing)
                        .padding(.trailing, 6)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack {
                        Label(state.isPaused ? "En pausa" : "Caminata en curso", systemImage: state.isPaused ? "pause.fill" : "figure.walk")
                            .font(.caption)
                            .foregroundStyle(state.isPaused ? .orange : colour)
                        Spacer()
                        PauseToggle(isPaused: state.isPaused)
                    }
                    .padding(.horizontal, 6)
                }
            } compactLeading: {
                Image(systemName: state.isPaused ? "pause.fill" : "figure.walk")
                    .foregroundStyle(state.isPaused ? .orange : colour)
            } compactTrailing: {
                WalkClock(state: state)
                    .frame(maxWidth: 52)
                    .font(.caption.weight(.semibold))
            } minimal: {
                Image(systemName: state.isPaused ? "pause.fill" : "figure.walk")
                    .foregroundStyle(state.isPaused ? .orange : colour)
            }
            .keylineTint(colour)
        }
    }
}

/// The clock runs on its own from `clockStart`, and freezes at `pausedAt`, so
/// the app does not have to send an update every second to keep it moving.
struct WalkClock: View {
    let state: LiveWalkState

    var body: some View {
        Text(
            timerInterval: state.clockStart...Date.distantFuture,
            pauseTime: state.pausedAt,
            countsDown: false,
            showsHours: true
        )
        .monospacedDigit()
        .multilineTextAlignment(.center)
    }
}

/// Pause or resume without unlocking: the intent runs in the app, which is
/// already awake recording the walk.
private struct PauseToggle: View {
    let isPaused: Bool

    var body: some View {
        Group {
            if isPaused {
                Button(intent: ResumeWalkIntent()) {
                    Label("Reanudar", systemImage: "play.fill")
                }
                .tint(.green)
            } else {
                Button(intent: PauseWalkIntent()) {
                    Label("Pausar", systemImage: "pause.fill")
                }
                .tint(.orange)
            }
        }
        .font(.caption.weight(.semibold))
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.capsule)
    }
}

private struct Figure: View {
    let label: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.callout.weight(.semibold))
                .monospacedDigit()
        }
    }
}

private struct LockScreenWalk: View {
    let state: LiveWalkState
    /// The app has not checked in for a while: it was probably closed, and
    /// nothing is recording. Better to say so than to keep a clock running.
    var isStale = false

    var body: some View {
        let colour = Color(hex: state.routeColor)

        HStack(spacing: 14) {
            ZStack {
                Circle().fill(state.isPaused ? Color.orange.opacity(0.22) : colour.opacity(0.22))
                Image(systemName: state.isPaused ? "pause.fill" : "figure.walk")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(state.isPaused ? .orange : colour)
            }
            .frame(width: 44, height: 44)

            VStack(alignment: .leading, spacing: 2) {
                Text(isStale ? "Abrí Caminata para seguir" : state.isPaused ? "En pausa" : "Caminata en curso")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(isStale ? Color.orange : Color.secondary)
                Text(LiveFormat.distance(state.distance))
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 6) {
                // The figure the lock screen is woken up for: big, bold and at
                // full contrast, orange while paused.
                WalkClock(state: state)
                    .font(.system(size: 40, weight: .bold, design: .rounded))
                    .foregroundStyle(state.isPaused ? Color.orange : Color.primary)
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                    .frame(maxWidth: 170, alignment: .trailing)
                    .multilineTextAlignment(.trailing)

                if !isStale {
                    PauseToggle(isPaused: state.isPaused)
                }
            }
        }
    }
}
