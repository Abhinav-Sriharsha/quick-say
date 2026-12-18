import SwiftUI

struct MoneyView: View {
    @EnvironmentObject private var store: Store
    @State private var editing: Entry?

    var body: some View {
        let days = store.weekDays.map { Store.DayTotal(date: $0, cents: store.spent(on: $0)) }
        let top = max(1, days.map(\.cents).max() ?? 1)
        let total = days.reduce(0) { $0 + $1.cents }
        let groups = store.weekByCategory
        let biggest = max(1, groups.first?.cents ?? 1)

        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("This week").font(.headline).foregroundStyle(Color.qsMuted)
                Text(Money.format(total, store.settings.currency))
                    .font(.system(size: 56, weight: .bold))
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                    .padding(.top, 6)

                HStack(alignment: .bottom, spacing: 6) {
                    ForEach(days) { day in
                        dayBar(day.date, day.cents, top: top)
                    }
                }
                .frame(height: 170, alignment: .bottom)
                .padding(.top, 20)

                if groups.isEmpty {
                    Text("No spending saved this week.")
                        .foregroundStyle(Color.qsMuted)
                        .padding(.top, 28)
                } else {
                    Text("Where it went").font(.title3.bold()).padding(.top, 32).padding(.bottom, 14)
                    ForEach(groups) { group in
                        categoryBar(group.category, group.cents, biggest: biggest)
                    }
                    Text("Recent").font(.title3.bold()).padding(.top, 20)
                    ForEach(store.weekExpenses.sorted { $0.created > $1.created }.prefix(30)) { entry in
                        EntryRow(entry: entry) { editing = entry }
                        Divider().overlay(Color.qsTrack)
                    }
                }
            }
            .padding(24)
        }
        .sheet(item: $editing) { EditEntryView(entry: $0) }
    }

    private func dayBar(_ day: Date, _ cents: Int, top: Int) -> some View {
        let isToday = Calendar.current.isDateInToday(day)
        return VStack(spacing: 8) {
            Text(cents > 0 ? "\(Int((Double(cents) / 100).rounded()))" : " ")
                .font(.caption.weight(.semibold))
                .foregroundStyle(isToday ? Color.qsAccent : Color.qsMuted)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            RoundedRectangle(cornerRadius: 8)
                .fill(isToday ? Color.qsAccent : (cents > 0 ? Color(white: 0.35) : Color.qsTrack))
                .frame(width: 30, height: max(4, 115 * CGFloat(cents) / CGFloat(top)))
            Text(day, format: .dateTime.weekday(.abbreviated))
                .font(.caption)
                .foregroundStyle(Color.qsMuted)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(day.formatted(.dateTime.weekday(.wide))), \(Money.format(cents, store.settings.currency))")
    }

    private func categoryBar(_ category: SpendCategory, _ cents: Int, biggest: Int) -> some View {
        VStack(spacing: 8) {
            HStack {
                Text(category.label)
                Spacer()
                Text(Money.format(cents, store.settings.currency)).monospacedDigit()
            }
            .font(.body.weight(.semibold))
            GeometryReader { box in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.qsTrack)
                    Capsule().fill(Color(white: 0.8))
                        .frame(width: box.size.width * CGFloat(cents) / CGFloat(biggest))
                }
            }
            .frame(height: 8)
            .accessibilityHidden(true)
        }
        .padding(.bottom, 18)
    }
}
