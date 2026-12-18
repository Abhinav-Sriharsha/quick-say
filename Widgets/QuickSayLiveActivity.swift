import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

@main
struct QuickSayWidgets: WidgetBundle {
    var body: some Widget {
        QuickSayLiveActivity()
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
                        } else if state.isMoment {
                            CreatureView(state: state, isStale: context.isStale, width: 48)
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
                        } else if state.phase == .focus, let end = state.focusUntil, !context.isStale {
                            Text(timerInterval: Date()...max(end, Date()), countsDown: true)
                                .font(.system(size: 28, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(Color.qsAccent)
                                .multilineTextAlignment(.trailing)
                                .frame(maxWidth: 110, alignment: .trailing)
                        } else if state.isMoment {
                            EmptyView()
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
                        } else if state.isMoment {
                            MomentPanel(state: state, isStale: context.isStale)
                        } else {
                            TodayPanel(state: state)
                        }
                    }
                    .padding(.horizontal, 10)
                }
            } compactLeading: {
                // Experiment: Apple's documentation says a tap on the small island always opens the app,
                // but if this iOS runs buttons here, a tap on the creature starts listening instead.
                // If it doesn't, the tap opens the app exactly as before.
                Button(intent: TalkIntent()) {
                    IslandBuddy(state: state, startedAt: context.attributes.startedAt, isStale: context.isStale, width: 30)
                }
                .buttonStyle(.plain)
            } compactTrailing: {
                if state.isAway(context.isStale) {
                    if state.idle == .peek { PeekingBuddy(buddy: state.buddy, mood: state.mood) }
                } else if state.phase == .focus, let end = state.focusUntil, !context.isStale {
                    // The focus countdown ticks by itself.
                    Text(timerInterval: Date()...max(end, Date()), countsDown: true)
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(Color.qsAccent)
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 46)
                } else if state.phase == .focus {
                    CompactStatus(phase: .saved)
                } else {
                    CompactStatus(phase: state.phase)
                }
            } minimal: {
                BuddyView(buddy: state.buddy, mood: state.mood, width: 24)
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

    /// The creature has gone off to the right and the island has shrunk.
    /// The app marks the island stale when the idle time runs out, so this happens even when the app is closed.
    func isAway(_ isStale: Bool) -> Bool {
        phase == .resting && idle != .stay && (dozing || isStale)
    }

    var isMoment: Bool { phase == .moment || phase == .focus }

    /// The animation to play now, if any. A moment's animation stops when the island goes stale.
    func liveRoutine(_ isStale: Bool) -> Routine? {
        switch phase {
        case .saved: return .celebrate
        case .moment, .focus: return isStale ? nil : routine
        default: return nil
        }
    }
}

/// The creature with whatever it should be doing right now.
private struct CreatureView: View {
    var state: QuickSayAttributes.ContentState
    var isStale: Bool
    var width: CGFloat

    var body: some View {
        if let routine = state.liveRoutine(isStale) {
            Flipbook(routine: routine, buddy: state.buddy, since: state.routineSince, width: width)
        } else if state.phase == .focus {
            BuddyView(buddy: state.buddy, mood: .happy, width: width)      // focus finished
        } else if state.mood == .resting {
            Flipbook(routine: .idle, buddy: state.buddy, since: state.awakeSince, width: width)
        } else {
            BuddyView(buddy: state.buddy, mood: state.mood, width: width)
        }
    }
}

// MARK: - The creature in the small island

/// The creature in the small island: idle moves while resting, or a moment's animation (see Flipbook).
private struct IslandBuddy: View {
    var state: QuickSayAttributes.ContentState
    var startedAt: Date
    var isStale: Bool
    var width: CGFloat

    private var height: CGFloat { width * 19 / 24 }

    var body: some View {
        if state.isAway(isStale) {
            // Nothing on the left, so the island shrinks back.
            Color.clear.frame(width: 1, height: 1)
        } else {
            CreatureView(state: state, isStale: isStale, width: width)
            .frame(width: width, height: height)
            .clipped()
            .transition(.move(edge: .trailing).combined(with: .opacity))
            .accessibilityElement()
            .accessibilityLabel("QuickSay")
        }
    }
}

/// When away in Peek mode: just the creature's face, peeking in from the right edge.
private struct PeekingBuddy: View {
    var buddy: Buddy
    var mood: Mood

    var body: some View {
        BuddyView(buddy: buddy, mood: mood == .sleeping ? .sleeping : .resting, width: 30)
            .scaleEffect(x: -1, y: 1)          // turn it to face left, toward the camera
            .frame(width: 13, height: 24, alignment: .leading)
            .clipped()
            .transition(.move(edge: .trailing))
            .accessibilityLabel("QuickSay")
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
        case .resting, .moment, .focus:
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
        VStack(alignment: alignment, spacing: 0) {
            Text(label)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.qsLabel)
            Text(value)
                .font(.system(size: 21, weight: .bold, design: .rounded))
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
        VStack(alignment: .leading, spacing: 4) {
            GeometryReader { box in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.qsTrack)
                    Capsule()
                        .fill(state.leftCents < 0 ? Color.qsWarn : Color.qsAccent)
                        .frame(width: max(6, box.size.width * state.leftFraction))
                }
            }
            .frame(height: 4)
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
        .frame(height: 32)
        .background(filled ? Color.qsAccent : Color.qsTrack, in: Capsule())
    }
}

/// A moment's message, or the focus timer, under the creature.
private struct MomentPanel: View {
    var state: QuickSayAttributes.ContentState
    var isStale: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(headline)
                .font(.system(size: 20, weight: .bold, design: .rounded))
                .foregroundStyle(Color.white)
                .lineLimit(1)
            if !message.isEmpty {
                Text(message)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.85))
                    .lineLimit(2)
            }
            if state.phase == .focus, !isStale {
                Button(intent: StopFocusIntent()) {
                    PillLabel(text: "Stop focus", filled: false, wide: false)
                }
                .buttonStyle(.plain)
                .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var headline: String {
        if state.phase == .focus { return isStale ? "Focus done" : "Focusing" }
        return state.title
    }

    private var message: String {
        if state.phase == .focus { return isStale ? "Nice work!" : "I'll keep the time." }
        return state.text
    }
}

private struct LockScreenView: View {
    var state: QuickSayAttributes.ContentState
    var startedAt: Date
    var isStale: Bool

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 14) {
                CreatureView(state: state, isStale: isStale, width: 44)
                if state.isMoment {
                    Spacer(minLength: 0)
                } else if state.isTalking {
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
            if state.isTalking {
                SpeakingPanel(state: state)
            } else if state.isMoment {
                MomentPanel(state: state, isStale: isStale)
            } else {
                TodayPanel(state: state)
            }
        }
        .padding(16)
    }
}
