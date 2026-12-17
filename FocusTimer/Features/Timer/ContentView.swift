import SwiftUI

struct ContentView: View {
    @EnvironmentObject var engine: SessionEngine
    @EnvironmentObject var settings: AppSettings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var syncCoordinator = SyncCoordinator.shared
    @ObservedObject private var updater  = UpdateChecker.shared
    @ObservedObject private var updaterW = AutoUpdater.shared
    @State private var breakPrompt: String = ""
    @FocusState private var isTaskFieldFocused: Bool

    var body: some View {
        VStack(spacing: 20) {
            TimerHeaderBar(engine: engine, labelFont: .headline, spacing: 7)

            TaskLabelField(engine: engine, font: .caption, focus: $isTaskFieldFocused)

            RemoteSessionCaptionView(coordinator: syncCoordinator, engine: engine)

            TimerRingView(
                engine: engine,
                size: 180,
                trackWidth: 10,
                glowWidth: 20,
                blurRadius: 6,
                timeFontSize: 40,
                statusFont: .caption2
            )

            StepDotsRow(
                schedule: engine.currentSchedule,
                completedWorkSteps: engine.completedWorkSteps,
                dotSize: 8,
                spacing: 10
            )

            ScheduleCaptionView(schedule: engine.currentSchedule, completedWorkSteps: engine.completedWorkSteps, currentKind: engine.currentStep.kind, stepIndex: engine.currentStepIndex)

            // Break prompt
            if engine.currentStep.kind != .work, !breakPrompt.isEmpty {
                Text(breakPrompt)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
            }

            TimerControlsRow(engine: engine, spacing: 14, minWidth: 56)

            GoalFooterView(engine: engine)

            if UpdateBannersView.hasContent(updater: updater, autoUpdater: updaterW) {
                UpdateBannersView(updater: updater, autoUpdater: updaterW)
            }
        }
        .padding(24)
        .frame(width: 300)
        .animation(.easeInOut(duration: 0.35), value: engine.currentStep)
        .onAppear {
            if engine.currentStep.kind != .work {
                breakPrompt = BreakPrompts.roll()
            }
        }
        .onChange(of: engine.currentStep) { _, step in
            if step.kind != .work {
                breakPrompt = BreakPrompts.roll()
            }
        }
    }
}
