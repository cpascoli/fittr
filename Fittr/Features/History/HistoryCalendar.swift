import SwiftUI

/// The arithmetic of a month laid out in Monday-first weeks.
enum HistoryCalendar {
    static func mondayFirst(_ calendar: Calendar = .current) -> Calendar {
        var calendar = calendar
        calendar.firstWeekday = 2
        return calendar
    }

    static func monthStart(of date: Date, calendar: Calendar = .current) -> Date {
        calendar.dateInterval(of: .month, for: date)?.start ?? calendar.startOfDay(for: date)
    }

    /// The days of `month` in rows of seven, Monday first, with `nil` for the
    /// cells before the 1st and after the last day.
    static func weeks(of month: Date, calendar: Calendar = .current) -> [[Date?]] {
        let calendar = mondayFirst(calendar)
        let first = monthStart(of: month, calendar: calendar)
        let dayCount = calendar.range(of: .day, in: .month, for: first)?.count ?? 30
        // Weekday 1 is Sunday; shift so Monday is column 0.
        let leading = (calendar.component(.weekday, from: first) + 5) % 7
        var cells: [Date?] = Array(repeating: nil, count: leading)
        cells += (0..<dayCount).map { calendar.date(byAdding: .day, value: $0, to: first) }
        while cells.count % 7 != 0 { cells.append(nil) }
        return stride(from: 0, to: cells.count, by: 7).map { Array(cells[$0..<$0 + 7]) }
    }

    /// Single-letter weekday headings, Monday first.
    static func weekdaySymbols(calendar: Calendar = .current) -> [String] {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        return Array(symbols[1...] + symbols[..<1])
    }
}

/// A month at a glance: which days had a workout and which had food logged.
/// Tapping a day selects it; the screen around this shows what happened on it.
struct HistoryMonthGrid: View {
    @Binding var month: Date
    @Binding var selectedDay: Date
    let workoutDays: Set<Date>
    let foodDays: Set<Date>

    private let calendar = Calendar.current
    private var today: Date { calendar.startOfDay(for: .now) }
    private var isCurrentMonth: Bool { HistoryCalendar.monthStart(of: .now) == month }

    var body: some View {
        VStack(spacing: 10) {
            header
            HStack(spacing: 0) {
                ForEach(Array(HistoryCalendar.weekdaySymbols().enumerated()), id: \.offset) { _, symbol in
                    Text(symbol)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                }
            }
            .accessibilityHidden(true)
            VStack(spacing: 4) {
                ForEach(Array(HistoryCalendar.weeks(of: month).enumerated()), id: \.offset) { _, week in
                    HStack(spacing: 0) {
                        ForEach(Array(week.enumerated()), id: \.offset) { _, day in
                            if let day {
                                cell(day)
                            } else {
                                Color.clear.frame(maxWidth: .infinity).frame(height: 44)
                            }
                        }
                    }
                }
            }
            legend
        }
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 30).onEnded { drag in
                guard abs(drag.translation.width) > abs(drag.translation.height) * 1.5 else { return }
                shift(drag.translation.width < 0 ? 1 : -1)
            }
        )
    }

    private var header: some View {
        HStack {
            Button {
                shift(-1)
            } label: {
                Image(systemName: "chevron.left")
                    .frame(width: 44, height: 36)
            }
            .accessibilityLabel("Previous month")
            .accessibilityIdentifier("history.previousMonth")
            Spacer()
            Text(month.formatted(.dateTime.month(.wide).year()))
                .font(.headline)
                .accessibilityIdentifier("history.month")
            Spacer()
            Button {
                shift(1)
            } label: {
                Image(systemName: "chevron.right")
                    .frame(width: 44, height: 36)
            }
            .disabled(isCurrentMonth)
            .accessibilityLabel("Next month")
        }
        // Borderless, or a tap anywhere in the list row presses every button in it.
        .buttonStyle(.borderless)
    }

    private func cell(_ day: Date) -> some View {
        let isSelected = day == selectedDay
        let isFuture = day > today
        let hasWorkout = workoutDays.contains(day)
        let hasFood = foodDays.contains(day)
        return Button {
            selectedDay = day
        } label: {
            VStack(spacing: 3) {
                Text("\(calendar.component(.day, from: day))")
                    .font(.callout.weight(day == today ? .bold : .regular))
                    .monospacedDigit()
                    .foregroundStyle(isFuture ? Color.secondary.opacity(0.5) : day == today ? FittrTheme.accent : .primary)
                HStack(spacing: 3) {
                    Circle()
                        .fill(hasWorkout ? FittrTheme.accent : .clear)
                        .frame(width: 5, height: 5)
                    Circle()
                        .fill(hasFood ? FittrTheme.warning : .clear)
                        .frame(width: 5, height: 5)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 44)
            .background(
                isSelected ? FittrTheme.cardElevated : .clear,
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isFuture)
        .accessibilityLabel(accessibilityLabel(day, hasWorkout: hasWorkout, hasFood: hasFood))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("history.day.\(calendar.component(.day, from: day))")
    }

    private var legend: some View {
        HStack(spacing: 16) {
            legendItem("Workout", FittrTheme.accent)
            legendItem("Food logged", FittrTheme.warning)
            Spacer()
            if selectedDay != today || !isCurrentMonth {
                Button("Today") {
                    month = HistoryCalendar.monthStart(of: .now)
                    selectedDay = today
                }
                .font(.caption.weight(.semibold))
                .buttonStyle(.borderless)
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    private func legendItem(_ title: String, _ color: Color) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(title)
        }
    }

    private func accessibilityLabel(_ day: Date, hasWorkout: Bool, hasFood: Bool) -> String {
        var parts = [day.formatted(.dateTime.weekday(.wide).day().month(.wide))]
        if hasWorkout { parts.append("workout") }
        if hasFood { parts.append("food logged") }
        return parts.joined(separator: ", ")
    }

    /// Moves a month and brings the selection with it: to today in the current
    /// month, otherwise to the last day of the month that has anything on it.
    private func shift(_ months: Int) {
        guard let moved = calendar.date(byAdding: .month, value: months, to: month) else { return }
        let target = HistoryCalendar.monthStart(of: moved)
        guard target <= HistoryCalendar.monthStart(of: .now) else { return }
        month = target
        if target == HistoryCalendar.monthStart(of: .now) {
            selectedDay = today
        } else {
            let days = HistoryCalendar.weeks(of: target).flatMap { $0 }.compactMap { $0 }
            let marked = days.last { workoutDays.contains($0) || foodDays.contains($0) }
            selectedDay = marked ?? days.first ?? target
        }
    }
}
