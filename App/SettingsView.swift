import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var voice: VoiceController
    @State private var confirmDelete = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Who lives on your island") {
                    BuddyPicker(selection: $store.settings.buddy)
                        .listRowInsets(EdgeInsets(top: 12, leading: 12, bottom: 12, trailing: 12))
                }
                Section("Money") {
                    LimitField()
                    Picker("Currency", selection: $store.settings.currency) {
                        ForEach(["USD", "EUR", "GBP", "INR", "CAD", "AUD"], id: \.self) { Text($0) }
                    }
                }
                Section {
                    Toggle("Evening nudge", isOn: $store.settings.nudgeOn)
                    if store.settings.nudgeOn {
                        DatePicker("Time", selection: nudgeTime, displayedComponents: .hourAndMinute)
                    }
                } footer: {
                    Text("One question a day: anything you missed?")
                }
                Section {
                    Toggle("Go back after tapping the island", isOn: $store.settings.jumpBack)
                } footer: {
                    Text("Tapping the island opens QuickSay. With this on, it starts listening and goes straight back to the Home Screen, so you talk in the island.")
                }
                Section("Island") {
                    Picker("When not in use", selection: $store.settings.idleStyle) {
                        ForEach(IdleStyle.allCases) { Text($0.label).tag($0) }
                    }
                    if store.settings.idleStyle != .stay {
                        Picker("After", selection: $store.settings.idleSeconds) {
                            Text("10 seconds").tag(10)
                            Text("30 seconds").tag(30)
                            Text("1 minute").tag(60)
                            Text("2 minutes").tag(120)
                            Text("5 minutes").tag(300)
                        }
                    }
                }
                Section {
                    Toggle("Talk over other apps", isOn: $store.settings.keepVoiceReady)
                        .onChange(of: store.settings.keepVoiceReady) { _, on in
                            if !on { voice.coolDown() }
                        }
                    if store.settings.keepVoiceReady {
                        Picker("Stay ready for", selection: $store.settings.readyMinutes) {
                            Text("10 minutes").tag(10)
                            Text("1 hour").tag(60)
                            Text("4 hours").tag(240)
                            Text("All day").tag(1440)
                        }
                    }
                } footer: {
                    Text("After you talk, QuickSay stays ready so Talk in the island listens without opening the app. The microphone is off while it waits. Longer times use more battery.")
                }
                Section {
                    NavigationLink("All notes") { NotesView() }
                }
                Section {
                    Text("To talk without opening the app, add the \u{201C}Talk to QuickSay\u{201D} control to Control Center, or choose it for the Action button: Settings app > Action Button > Controls.")
                        .font(.subheadline)
                }
                Section {
                    LabeledContent("Version", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")
                }
                Section {
                    Button("Delete everything", role: .destructive) { confirmDelete = true }
                } footer: {
                    Text(voice.worksOffline
                         ? "Your voice and your data stay on this phone."
                         : "Your data stays on this phone. Apple turns your speech into text on its servers, because your phone's language has no offline speech.")
                }
            }
            .navigationTitle("Settings")
            .confirmationDialog("Delete all expenses, reminders and notes?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete everything", role: .destructive) { store.deleteEverything() }
            } message: {
                Text("This can't be undone.")
            }
        }
    }

    private var nudgeTime: Binding<Date> {
        Binding {
            Calendar.current.startOfDay(for: Date()).addingTimeInterval(Double(store.settings.nudgeMinutes) * 60)
        } set: { date in
            let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
            store.settings.nudgeMinutes = (parts.hour ?? 21) * 60 + (parts.minute ?? 0)
        }
    }
}

struct LimitField: View {
    @EnvironmentObject private var store: Store

    var body: some View {
        LabeledContent("Daily limit") {
            TextField("Daily limit", value: Binding(
                get: { Decimal(store.settings.limitCents) / 100 },
                set: { store.settings.limitCents = max(0, $0.cents) }
            ), format: .currency(code: store.settings.currency))
            .keyboardType(.decimalPad)
            .multilineTextAlignment(.trailing)
        }
    }
}

struct BuddyPicker: View {
    @Binding var selection: Buddy

    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
            ForEach(Buddy.allCases) { buddy in
                Button { selection = buddy } label: {
                    VStack(spacing: 8) {
                        LivelyBuddy(buddy: buddy, mood: .resting, width: 64)
                            .frame(maxWidth: .infinity, minHeight: 72)
                            .background(Color.black, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: 20, style: .continuous)
                                    .strokeBorder(selection == buddy ? Color.qsAccent : Color.qsTrack, lineWidth: selection == buddy ? 3 : 1)
                            }
                        Text(buddy == .eyes ? "Eyes" : buddy.name)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(selection == buddy ? Color.qsAccent : Color.white)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(buddy.name). \(buddy.about)")
                .accessibilityAddTraits(selection == buddy ? .isSelected : [])
            }
        }
    }
}

struct NotesView: View {
    @EnvironmentObject private var store: Store
    @State private var editing: Entry?

    var body: some View {
        List {
            if store.notes.isEmpty {
                Text("Say \u{201C}note\u{201D} followed by anything, and it lands here.")
                    .foregroundStyle(Color.qsMuted)
            }
            ForEach(store.notes) { note in
                Button { editing = note } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(note.title).foregroundStyle(Color.white)
                        Text(note.created, format: .dateTime.month().day().hour().minute())
                            .font(.caption)
                            .foregroundStyle(Color.qsMuted)
                    }
                }
            }
        }
        .navigationTitle("Notes")
        .sheet(item: $editing) { EditEntryView(entry: $0) }
    }
}

struct WelcomeView: View {
    @EnvironmentObject private var store: Store
    @State private var asking = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text("Say it, done.")
                    .font(.system(size: 44, weight: .bold))
                Text("Tap the island and say \u{201C}spent 6.70 on a shake\u{201D} or \u{201C}remind me to call mom at 6\u{201D}.")
                    .font(.title3)
                    .foregroundStyle(Color.qsMuted)
                Text("Pick who lives there").font(.title3.bold())
                BuddyPicker(selection: $store.settings.buddy)
                Text(store.settings.buddy.about).foregroundStyle(Color.qsMuted)
                LimitField()
                    .padding(16)
                    .background(Color.qsCard, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                Button {
                    asking = true
                    Task {
                        _ = await VoiceController.requestPermission()
                        _ = await Notifier.requestPermission()
                        Notifier.scheduleNudge(store.settings)
                        store.settings.onboarded = true
                        IslandController.shared.start()
                        asking = false
                    }
                } label: {
                    Text("Start").frame(maxWidth: .infinity)
                }
                .buttonStyle(AccentPill())
                .disabled(asking)
                Text("QuickSay will ask to use the microphone, speech recognition and notifications.")
                    .font(.footnote)
                    .foregroundStyle(Color.qsMuted)
            }
            .padding(24)
        }
    }
}
