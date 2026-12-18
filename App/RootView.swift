import SwiftUI

struct RootView: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var voice: VoiceController
    @EnvironmentObject private var router: Router

    var body: some View {
        ZStack {
            Color.qsGround.ignoresSafeArea()
            if store.settings.onboarded {
                VStack(spacing: 0) {
                    Group {
                        switch router.tab {
                        case .today: TodayView()
                        case .money: MoneyView()
                        case .settings: SettingsView()
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    TabStrip()
                }
                if voice.phase != .idle {
                    SpeakOverlay()
                        .transition(.opacity)
                }
            } else {
                WelcomeView()
            }
        }
        .animation(.easeOut(duration: 0.2), value: voice.phase == .idle)
        .tint(.qsAccent)
    }
}

extension Color {
    static let qsGround = Color(red: 0.059, green: 0.067, blue: 0.082)
    static let qsCard = Color(red: 0.102, green: 0.114, blue: 0.141)
}

private struct TabStrip: View {
    @EnvironmentObject private var router: Router
    @EnvironmentObject private var voice: VoiceController

    var body: some View {
        HStack {
            tab(.today, "Today", "list.bullet")
            Spacer()
            tab(.money, "Money", "chart.bar.fill")
            Spacer()
            tab(.settings, "Settings", "slider.horizontal.3")
            Spacer()
            Button { voice.startFromApp() } label: {
                Image(systemName: "mic.fill")
                    .font(.title3.bold())
                    .foregroundStyle(Color.qsInk)
                    .frame(width: 56, height: 56)
                    .background(Color.qsAccent, in: Circle())
            }
            .accessibilityLabel("Talk")
        }
        .padding(.horizontal, 20)
        .padding(.top, 10)
        .padding(.bottom, 4)
        .background(Color.qsGround)
        .overlay(alignment: .top) { Rectangle().fill(Color.qsTrack).frame(height: 1) }
    }

    private func tab(_ tab: Router.Tab, _ title: String, _ icon: String) -> some View {
        Button { router.tab = tab } label: {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.title3)
                Text(title).font(.caption.weight(.semibold))
            }
            .frame(width: 72, height: 56)
            .foregroundStyle(router.tab == tab ? Color.qsAccent : Color.qsMuted)
        }
        .accessibilityAddTraits(router.tab == tab ? .isSelected : [])
    }
}

/// The small popup at the top, on a plain dark screen.
private struct SpeakOverlay: View {
    @EnvironmentObject private var voice: VoiceController
    @EnvironmentObject private var store: Store

    var body: some View {
        ZStack(alignment: .top) {
            Color.qsGround.ignoresSafeArea()
            VStack(spacing: 20) {
                card
                    .padding(20)
                    .frame(maxWidth: .infinity, minHeight: 140)
                    .background(Color.qsCard, in: RoundedRectangle(cornerRadius: 36, style: .continuous))
                if case .saved = voice.phase {
                    Text("Swipe up to go back")
                        .font(.subheadline)
                        .foregroundStyle(Color.qsMuted)
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 8)
        }
    }

    @ViewBuilder private var card: some View {
        switch voice.phase {
        case .saved(let entries):
            VStack(alignment: .leading, spacing: 14) {
                ForEach(entries) { entry in
                    HStack(spacing: 14) {
                        BuddyView(buddy: store.settings.buddy, mood: entry.kind == .reminder ? .wink : .happy, width: 56)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.title).font(.title3.weight(.semibold)).lineLimit(2)
                            Text(entry.detail).font(.subheadline).foregroundStyle(Color.qsMuted)
                        }
                        Spacer(minLength: 8)
                        if let cents = entry.cents {
                            Text(Money.format(cents, store.settings.currency))
                                .font(.title2.bold())
                                .foregroundStyle(Color.qsAccent)
                        } else {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.title)
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(Color.qsInk, Color.qsAccent)
                                .accessibilityLabel("Saved")
                        }
                    }
                }
                HStack {
                    Text("\(Money.format(abs(store.leftToday), store.settings.currency)) \(store.leftToday < 0 ? "over" : "left") today")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Button("Undo") { Task { await voice.undo() } }
                        .buttonStyle(QuietPill())
                }
            }
        case .failed(let message):
            HStack(spacing: 14) {
                BuddyView(buddy: store.settings.buddy, mood: .worried, width: 56)
                Text(message).font(.headline)
                Spacer(minLength: 0)
            }
        default:
            VStack(alignment: .leading, spacing: 18) {
                Text(voice.transcript.isEmpty ? "Say it" : voice.transcript)
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(voice.transcript.isEmpty ? Color.qsMuted : Color.white)
                    .frame(maxWidth: .infinity, alignment: .leading)
                HStack {
                    LivelyBuddy(buddy: store.settings.buddy, mood: voice.phase == .thinking ? .thinking : .listening, width: 56)
                    Spacer()
                    Button("Cancel") { voice.cancel() }
                        .buttonStyle(QuietPill())
                    Button("Done") { Task { await voice.finish() } }
                        .buttonStyle(AccentPill())
                }
            }
        }
    }
}

/// A buddy that breathes and blinks. Used inside the app, where animation is free.
struct LivelyBuddy: View {
    var buddy: Buddy
    var mood: Mood
    var width: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if reduceMotion {
            BuddyView(buddy: buddy, mood: mood, width: width)
        } else {
            TimelineView(.periodic(from: .now, by: 0.2)) { time in
                let tick = Int(time.date.timeIntervalSinceReferenceDate * 5)
                picture(tick)
            }
        }
    }

    @ViewBuilder private func picture(_ tick: Int) -> some View {
        if mood == .resting, tick % 20 == 0 {
            if buddy == .eyes {
                EyesShape(mood: .resting, closed: true)
                    .fill(Color.white)
                    .frame(width: width, height: width * 0.6)
                    .frame(width: width, height: width * 19 / 24)
            } else {
                BuddyBlinkFrame(buddy: buddy, width: width)
            }
        } else if mood == .resting, buddy != .eyes, tick % 8 >= 4 {
            Image("\(buddy.rawValue)_breathe")
                .resizable()
                .interpolation(.none)
                .frame(width: width, height: width * 19 / 24)
                .accessibilityHidden(true)
        } else {
            BuddyView(buddy: buddy, mood: mood, width: width)
        }
    }
}

struct AccentPill: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(Color.qsInk)
            .padding(.horizontal, 20)
            .frame(minHeight: 44)
            .background(Color.qsAccent.opacity(configuration.isPressed ? 0.7 : 1), in: Capsule())
    }
}

struct QuietPill: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(Color.white)
            .padding(.horizontal, 18)
            .frame(minHeight: 44)
            .background(Color.qsTrack.opacity(configuration.isPressed ? 0.7 : 1), in: Capsule())
    }
}

extension Entry {
    /// The small line under the title.
    var detail: String {
        switch kind {
        case .expense: return (category ?? .other).label
        case .note: return "Note"
        case .reminder:
            guard let due else { return "Reminder" }
            let time = due.formatted(date: .omitted, time: .shortened)
            if Calendar.current.isDateInToday(due) { return "Today, \(time)" }
            if Calendar.current.isDateInTomorrow(due) { return "Tomorrow, \(time)" }
            return due.formatted(.dateTime.weekday().month().day().hour().minute())
        }
    }
}
