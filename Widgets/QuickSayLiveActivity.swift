import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

@main
struct QuickSayWidgets: WidgetBundle {
    var body: some Widget {
        QuickSayLiveActivity()
        TalkControl()
    }
}

/// A button for Control Center, the Lock Screen and the Action button.
/// It starts listening in the island without opening the app.
struct TalkControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "TalkToQuickSay") {
            ControlWidgetButton(action: TalkIntent()) {
                Label("Talk to QuickSay", systemImage: "mic.fill")
            }
        }
        .displayName("Talk to QuickSay")
        .description("Start listening without opening the app.")
    }
}

struct QuickSayLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: QuickSayAttributes.self) { context in
            LockScreenView(state: context.state, startedAt: context.attributes.startedAt, isStale: context.isStale)
                .activityBackgroundTint(.black)
                .activitySystemActionForegroundColor(.white)
                .widgetURL(QuickSayLink.talk)
        } dynamicIsland: { context in
            let state = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Group {
                        if state.isTalking {
                            BuddyView(buddy: state.buddy, mood: state.mood, width: 44)
                        } else {
                            Stat(label: "Spent today", value: Money.format(state.spentCents, state.currency))
                        }
                    }
                    .padding(.leading, 10)
                    .padding(.top, 2)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Group {
                        if state.isTalking {
                            TalkingBadge(phase: state.phase)
                        } else {
                            Stat(label: state.leftCents < 0 ? "Over by" : "Left today",
                                 value: Money.format(abs(state.leftCents), state.currency),
                                 color: state.leftCents < 0 ? .qsWarn : .qsAccent, alignment: .trailing)
                        }
                    }
                    .padding(.trailing, 10)
                    .padding(.top, 2)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Group {
                        if state.isTalking {
                            SpeakingPanel(state: state)
                        } else {
                            TodayPanel(state: state)
                        }
                    }
                    .padding(.horizontal, 10)
                }
            } compactLeading: {
                IslandBuddy(state: state, startedAt: context.attributes.startedAt, isStale: context.isStale, width: 30)
            } compactTrailing: {
                CompactStatus(phase: state.phase)
            } minimal: {
                BuddyView(buddy: state.buddy, mood: state.restingOrSleepy(context.isStale), width: 24)
            }
            .widgetURL(QuickSayLink.talk)
            .keylineTint(.qsAccent)
        }
    }
}

private extension Color {
    static let qsWarn = Color(red: 1.0, green: 0.45, blue: 0.38)
    static let qsLabel = Color.white.opacity(0.62)
}

private extension QuickSayAttributes.ContentState {
    var isTalking: Bool { phase == .listening || phase == .thinking || phase == .message }

    /// The state goes stale at 10 PM, which is when the buddy falls asleep.
    func restingOrSleepy(_ isStale: Bool) -> Mood {
        isStale && phase == .resting && mood == .resting ? .sleeping : mood
    }
}

// MARK: - The creature in the small island

/// iOS does not run animations here between updates, but a timer text keeps ticking.
/// Two special fonts turn timers into masks:
/// - QuickSayBlink shows a closed-eye frame every 5 seconds (a blink).
/// - QuickSayShow keeps the creature out until `awakeUntil`, then lets it peek or hide.
/// If a font fails to load, the creature just stays out and doesn't blink.
private struct IslandBuddy: View {
    var state: QuickSayAttributes.ContentState
    var startedAt: Date
    var isStale: Bool
    var width: CGFloat

    private var height: CGFloat { width * 19 / 24 }

    var body: some View {
        let mood = state.restingOrSleepy(isStale)
        Group {
            if state.phase == .resting, state.idle != .stay {
                ZStack {
                    tucked(mood)
                    if !state.dozing {
                        out(mood)
                            .background(Color.black)
                            .mask { ShowMask(until: state.awakeUntil, width: width, height: height) }
                    }
                }
            } else {
                out(mood)
            }
        }
        .frame(width: width, height: height)
        .clipped()
        .accessibilityElement()
        .accessibilityLabel("QuickSay")
    }

    /// The creature fully out, blinking while it rests.
    private func out(_ mood: Mood) -> some View {
        ZStack {
            BuddyView(buddy: state.buddy, mood: mood, width: width)
            if mood == .resting {
                BuddyBlinkFrame(buddy: state.buddy, width: width)
                    .mask {
                        Text(timerInterval: startedAt...startedAt.addingTimeInterval(12 * 3600), countsDown: false)
                            .font(.custom("QuickSayBlink", fixedSize: width))
                            .lineLimit(1)
                            .multilineTextAlignment(.trailing)
                            .frame(width: width, height: height, alignment: .trailing)
                    }
            }
        }
    }

    /// Only the top of the head shows, or nothing at all.
    @ViewBuilder private func tucked(_ mood: Mood) -> some View {
        if state.idle == .peek {
            BuddyView(buddy: state.buddy, mood: mood == .sleeping ? .sleeping : .resting, width: width)
                .offset(y: height * 0.58)
        } else {
            Color.clear
        }
    }
}

/// Solid while the countdown runs, empty once it reaches 0:00.
private struct ShowMask: View {
    var until: Date
    var width: CGFloat
    var height: CGFloat

    var body: some View {
        Text(timerInterval: until.addingTimeInterval(-24 * 3600)...until, countsDown: true)
            .font(.custom("QuickSayShow", fixedSize: width))
            .lineLimit(1)
            .frame(width: width, height: height)
    }
}

// MARK: - Pieces

private struct CompactStatus: View {
    var phase: QuickSayAttributes.ContentState.Phase

    var body: some View {
        switch phase {
        case .saved:
            Image(systemName: "checkmark.circle.fill")
                .symbolRenderingMode(.palette)
                .foregroundStyle(Color.qsInk, Color.qsAccent)
                .accessibilityLabel("Saved")
        case .listening:
            Image(systemName: "waveform")
                .foregroundStyle(Color.qsAccent)
                .accessibilityLabel("Listening")
        case .thinking:
            Image(systemName: "ellipsis")
                .foregroundStyle(Color.qsMuted)
                .accessibilityLabel("Saving")
        case .message:
            Image(systemName: "exclamationmark.circle")
                .foregroundStyle(Color.qsAccent)
                .accessibilityLabel("Needs attention")
        case .resting:
            Color.clear.frame(width: 4, height: 4)
        }
    }
}

private struct TalkingBadge: View {
    var phase: QuickSayAttributes.ContentState.Phase

    var body: some View {
        Image(systemName: phase == .message ? "exclamationmark.circle" : "waveform")
            .font(.title2)
            .foregroundStyle(Color.qsAccent)
            .frame(height: 36)
            .accessibilityHidden(true)
    }
}

private struct Stat: View {
    var label: String
    var value: String
    var color: Color = .white
    var alignment: HorizontalAlignment = .leading

    var body: some View {
        VStack(alignment: alignment, spacing: 1) {
            Text(label)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.qsLabel)
            Text(value)
                .font(.system(size: 24, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
    }
}

private struct SpeakingPanel: View {
    var state: QuickSayAttributes.ContentState

    var body: some View {
        HStack(alignment: .bottom, spacing: 12) {
            Text(state.text.isEmpty ? "Listening…" : state.text)
                .font(.system(size: 19, weight: .semibold, design: .rounded))
                .foregroundStyle(state.text.isEmpty ? Color.qsLabel : Color.white)
                .lineLimit(2)
                .truncationMode(.head)
                .frame(maxWidth: .infinity, alignment: .leading)
            if state.phase == .listening {
                Button(intent: FinishIntent()) {
                    PillLabel(text: "Done", filled: true, wide: false)
                }
                .buttonStyle(.plain)
            } else if state.phase == .message, !state.voiceReady {
                Link(destination: QuickSayLink.talk) {
                    PillLabel(text: "Open", filled: true, wide: false)
                }
            }
        }
        .padding(.top, 4)
    }
}

private struct TodayPanel: View {
    var state: QuickSayAttributes.ContentState

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            GeometryReader { box in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.qsTrack)
                    Capsule()
                        .fill(state.leftCents < 0 ? Color.qsWarn : Color.qsAccent)
                        .frame(width: max(6, box.size.width * state.leftFraction))
                }
            }
            .frame(height: 5)
            .accessibilityHidden(true)

            InfoRow(icon: "arrow.uturn.backward.circle",
                    left: lastLine,
                    right: Text("Week ") + Text(Money.format(state.weekCents, state.currency)).bold())
            // The island is at most about 160 points tall, so the reminder row only shows when there is one.
            if state.nextTitle != nil {
                InfoRow(icon: "bell",
                        left: reminderLine,
                        right: Text("\(state.todayCount) today"))
            }

            HStack(spacing: 8) {
                if state.voiceReady {
                    Button(intent: TalkIntent()) { PillLabel(text: "Talk", icon: "mic.fill", filled: true) }
                        .buttonStyle(.plain)
                } else {
                    Link(destination: QuickSayLink.talk) { PillLabel(text: "Talk", icon: "mic.fill", filled: true) }
                }
                if let undo = state.undoLabel {
                    Button(intent: UndoIntent()) { PillLabel(text: undo, filled: false) }
                        .buttonStyle(.plain)
                }
            }
        }
    }

    private var lastLine: Text {
        guard let title = state.lastTitle, let date = state.lastDate else {
            return Text("Nothing saved yet today")
        }
        var line = Text(title)
        if let cents = state.lastCents {
            line = line + Text(" " + Money.format(cents, state.currency)).bold()
        }
        return line + Text(" · ") + Text(date, style: .time)
    }

    private var reminderLine: Text {
        guard let title = state.nextTitle, let date = state.nextDate else {
            return Text("No reminders coming up")
        }
        if Calendar.current.isDateInToday(date) {
            return Text(title) + Text(" · ") + Text(date, style: .time).bold()
        }
        return Text(title) + Text(" · ") + Text(date.formatted(.dateTime.weekday(.abbreviated).hour().minute())).bold()
    }
}

private struct InfoRow: View {
    var icon: String
    var left: Text
    var right: Text

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color.qsLabel)
                .frame(width: 14)
                .accessibilityHidden(true)
            left
                .lineLimit(1)
                .foregroundStyle(Color.white.opacity(0.9))
            Spacer(minLength: 8)
            right
                .lineLimit(1)
                .foregroundStyle(Color.qsLabel)
        }
        .font(.system(size: 13, weight: .medium))
        .monospacedDigit()
    }
}

private struct PillLabel: View {
    var text: String
    var icon: String?
    var filled: Bool
    var wide = true

    var body: some View {
        HStack(spacing: 6) {
            if let icon { Image(systemName: icon) }
            Text(text).lineLimit(1).minimumScaleFactor(0.7)
        }
        .font(.system(size: 16, weight: .bold, design: .rounded))
        .foregroundStyle(filled ? Color.qsInk : Color.white)
        .padding(.horizontal, 16)
        .frame(maxWidth: wide ? .infinity : nil)
        .frame(height: 34)
        .background(filled ? Color.qsAccent : Color.qsTrack, in: Capsule())
    }
}

private struct LockScreenView: View {
    var state: QuickSayAttributes.ContentState
    var startedAt: Date
    var isStale: Bool

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 14) {
                BuddyView(buddy: state.buddy, mood: state.restingOrSleepy(isStale), width: 44)
                if state.isTalking {
                    Spacer(minLength: 0)
                    TalkingBadge(phase: state.phase)
                } else {
                    Stat(label: "Spent today", value: Money.format(state.spentCents, state.currency))
                    Spacer(minLength: 0)
                    Stat(label: state.leftCents < 0 ? "Over by" : "Left today",
                         value: Money.format(abs(state.leftCents), state.currency),
                         color: state.leftCents < 0 ? .qsWarn : .qsAccent, alignment: .trailing)
                }
            }
            if state.isTalking { SpeakingPanel(state: state) } else { TodayPanel(state: state) }
        }
        .padding(16)
    }
}
