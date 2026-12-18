import SwiftUI

struct TodayView: View {
    @EnvironmentObject private var store: Store
    @State private var editing: Entry?

    private var left: Int { store.leftToday }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top) {
                    Text(Date.now, format: .dateTime.weekday(.wide).month(.wide).day())
                        .font(.headline)
                        .foregroundStyle(Color.qsMuted)
                    Spacer()
                    LivelyBuddy(buddy: store.settings.buddy, mood: store.restingMood, width: 64)
                }
                Text(Money.format(abs(left), store.settings.currency))
                    .font(.system(size: 64, weight: .bold))
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                    .foregroundStyle(Color.qsAccent)
                Text("\(left < 0 ? "over" : "left of") your \(Money.format(store.settings.limitCents, store.settings.currency)) limit")
                    .font(.headline.weight(.medium))
                bar.padding(.top, 18).padding(.bottom, 20)

                if store.todayList.isEmpty {
                    Text("Nothing yet today. Tap the mic and say \u{201C}spent 6.70 on a shake\u{201D}.")
                        .foregroundStyle(Color.qsMuted)
                        .padding(.top, 8)
                }
                ForEach(store.todayList) { entry in
                    EntryRow(entry: entry) { editing = entry }
                    Divider().overlay(Color.qsTrack)
                }
            }
            .padding(24)
        }
        .sheet(item: $editing) { EditEntryView(entry: $0) }
    }

    private var bar: some View {
        let limit = max(1, store.settings.limitCents)
        let part = min(1, max(0, Double(left) / Double(limit)))
        return GeometryReader { box in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.qsTrack)
                Capsule().fill(Color.qsAccent).frame(width: box.size.width * part)
            }
        }
        .frame(height: 10)
        .accessibilityHidden(true)
    }
}

struct EntryRow: View {
    @EnvironmentObject private var store: Store
    var entry: Entry
    var open: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            if entry.kind == .reminder {
                Button {
                    var changed = entry
                    changed.done.toggle()
                    store.update(changed)
                } label: {
                    Image(systemName: entry.done ? "checkmark.circle.fill" : "circle")
                        .font(.title2)
                        .foregroundStyle(entry.done ? Color.qsAccent : Color.qsMuted)
                        .frame(width: 32, height: 44)
                }
                .accessibilityLabel(entry.done ? "Mark as not done" : "Mark as done")
            } else {
                Image(systemName: entry.kind == .expense ? "dollarsign" : "note.text")
                    .font(.title3)
                    .foregroundStyle(Color.qsMuted)
                    .frame(width: 32, height: 44)
                    .accessibilityHidden(true)
            }
            Button(action: open) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.title)
                            .font(.body.weight(.semibold))
                            .strikethrough(entry.done)
                            .multilineTextAlignment(.leading)
                        Text(entry.detail).font(.subheadline).foregroundStyle(Color.qsMuted)
                    }
                    Spacer(minLength: 8)
                    if let cents = entry.cents {
                        Text(Money.format(cents, store.settings.currency))
                            .font(.body.weight(.semibold))
                            .monospacedDigit()
                    }
                }
                .contentShape(Rectangle())
            }
            .foregroundStyle(Color.white)
        }
        .padding(.vertical, 8)
    }
}

struct EditEntryView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var entry: Entry
    @State private var amount: Decimal
    @State private var hasDue: Bool
    @State private var due: Date

    init(entry: Entry) {
        _entry = State(initialValue: entry)
        _amount = State(initialValue: Decimal(entry.cents ?? 0) / 100)
        _hasDue = State(initialValue: entry.due != nil)
        _due = State(initialValue: entry.due ?? Date().addingTimeInterval(3600))
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Title", text: $entry.title, axis: .vertical)
                if entry.kind == .expense {
                    TextField("Amount", value: $amount, format: .currency(code: store.settings.currency))
                        .keyboardType(.decimalPad)
                    Picker("SpendCategory", selection: Binding(
                        get: { entry.category ?? .other },
                        set: { entry.category = $0 }
                    )) {
                        ForEach(SpendCategory.allCases) { Text($0.label).tag($0) }
                    }
                }
                if entry.kind == .reminder {
                    Toggle("Remind me at a time", isOn: $hasDue)
                    if hasDue { DatePicker("When", selection: $due) }
                }
                Section {
                    Button("Delete", role: .destructive) {
                        store.delete(entry)
                        dismiss()
                    }
                }
            }
            .navigationTitle("Edit")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        save()
                        dismiss()
                    }
                    .disabled(entry.title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func save() {
        if entry.kind == .expense {
            entry.cents = max(0, amount.cents)
        }
        if entry.kind == .reminder { entry.due = hasDue ? due : nil }
        store.update(entry)
    }
}

extension Decimal {
    /// Dollars to whole cents.
    var cents: Int {
        var value = self * 100
        var rounded = Decimal()
        NSDecimalRound(&rounded, &value, 0, .plain)
        return NSDecimalNumber(decimal: rounded).intValue
    }
}
