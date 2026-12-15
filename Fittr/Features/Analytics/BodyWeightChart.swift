import Charts
import SwiftUI

enum BodyWeightChartMode: String, CaseIterable, Identifiable {
    case weighIns
    case weeklyAverage

    var id: String { rawValue }

    var title: String {
        switch self {
        case .weighIns: "Weigh-ins"
        case .weeklyAverage: "7-day average"
        }
    }
}

/// Body weight over time, either as the raw weigh-ins or as a 7-day moving
/// average with one value per day. Dragging a finger across the chart picks the
/// nearest point and shows its value in the header, rather than in a callout
/// that the clipped plot would cut off. Body weight stays in kilograms.
struct BodyWeightChart: View {
    /// Every entry, not only the visible range: the average at the left edge
    /// needs the week before it.
    let entries: [BodyWeightEntry]
    let rangeStart: Date?
    let targetKg: Double?

    @Binding var mode: BodyWeightChartMode
    /// Full-screen use: the chart takes all the height it is given, the header
    /// shrinks to one line, and the mode picker and trend text are left to the
    /// screen around it.
    var fillsHeight = false
    @State private var selectedDate: Date?

    /// The axis tops out here unless a weigh-in is heavier.
    private static let axisCeilingKg: Double = 100

    var body: some View {
        VStack(alignment: .leading, spacing: fillsHeight ? 6 : 12) {
            if !fillsHeight {
                Picker("Chart", selection: $mode) {
                    ForEach(BodyWeightChartMode.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .pickerStyle(.segmented)
            }

            if points.isEmpty {
                EmptyHint(text: "No body-weight entries yet", systemImage: "scalemass")
                    .frame(maxHeight: fillsHeight ? .infinity : nil)
            } else if fillsHeight {
                compactHeader
                chart
            } else {
                header
                chart
                if mode == .weeklyAverage {
                    trendLines
                }
            }
        }
        .onChange(of: mode) { _, _ in selectedDate = nil }
    }

    // MARK: - Data

    private var weighIns: [DatedValue] {
        entries.map { DatedValue(date: $0.recordedAt, value: $0.weightKg) }
            .sorted { $0.date < $1.date }
    }

    private var weeklyAverage: [DatedValue] {
        WorkoutMath.dailyMovingAverage(values: weighIns, windowDays: 7)
    }

    /// The series for the current mode, trimmed to the visible range.
    private var points: [DatedValue] {
        let series = mode == .weighIns ? weighIns : weeklyAverage
        guard let rangeStart else { return series }
        let start = Calendar.current.startOfDay(for: rangeStart)
        return series.filter { $0.date >= start }
    }

    private var selectedPoint: DatedValue? {
        guard let selectedDate else { return nil }
        return points.min {
            abs($0.date.timeIntervalSince(selectedDate)) < abs($1.date.timeIntervalSince(selectedDate))
        }
    }

    /// From the target to 100 kg, so the distance left is the height of the
    /// chart. Widened only if a weigh-in falls outside it.
    private var axisDomain: ClosedRange<Double> {
        let values = points.map(\.value)
        let lightest = values.min() ?? Self.axisCeilingKg
        let heaviest = values.max() ?? Self.axisCeilingKg
        let lower = min(targetKg ?? floor(lightest - 1), floor(lightest))
        let upper = max(Self.axisCeilingKg, ceil(heaviest))
        return lower...max(upper, lower + 1)
    }

    // MARK: - Views

    /// The selected point when a finger is on the chart, the latest otherwise.
    private var header: some View {
        let point = selectedPoint ?? points.last
        return VStack(alignment: .leading, spacing: 2) {
            if let point {
                Text(headerCaption(for: point))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(String(format: "%.1f kg", point.value))
                        .font(.title2.weight(.bold))
                        .monospacedDigit()
                    if let rate = rangeRate {
                        Text(rateText(rate))
                            .font(.subheadline.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(rate.kgPerDay <= 0 ? FittrTheme.success : FittrTheme.warning)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("bodyWeight.selection")
    }

    /// The same reading on one line, so the chart keeps the height.
    private var compactHeader: some View {
        let point = selectedPoint ?? points.last
        return HStack(alignment: .firstTextBaseline, spacing: 10) {
            if let point {
                Text(String(format: "%.1f kg", point.value))
                    .font(.title3.weight(.bold))
                    .monospacedDigit()
                if let rate = rangeRate {
                    Text(rateText(rate))
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(rate.kgPerDay <= 0 ? FittrTheme.success : FittrTheme.warning)
                }
                Text(headerCaption(for: point))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("bodyWeight.selection")
    }

    private func headerCaption(for point: DatedValue) -> String {
        let isSelected = selectedPoint != nil
        switch mode {
        case .weighIns:
            let when = point.date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute())
            return isSelected ? when.uppercased() : "LATEST · \(when.uppercased())"
        case .weeklyAverage:
            let day = point.date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
            return "7-DAY AVERAGE · \(day.uppercased())"
        }
    }

    private var chart: some View {
        let domain = axisDomain
        return Chart {
            if let targetKg {
                RuleMark(y: .value("Target", targetKg))
                    .foregroundStyle(FittrTheme.success.opacity(0.8))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [5, 4]))
                    .annotation(position: .top, alignment: .trailing) {
                        Text("Target \(NumberFormatting.weight(targetKg, units: .metric))")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(FittrTheme.success)
                    }
            }
            switch mode {
            case .weighIns:
                ForEach(points) { point in
                    PointMark(
                        x: .value("Date", point.date),
                        y: .value("kg", point.value)
                    )
                    .foregroundStyle(FittrTheme.accent.opacity(selectedPoint == nil || selectedPoint == point ? 0.9 : 0.35))
                    .symbolSize(selectedPoint == point ? 110 : 40)
                }
            case .weeklyAverage:
                ForEach(points) { point in
                    // Filled down to the bottom of the axis, not to zero, or the
                    // fill runs out of the chart and over the cards beneath it.
                    AreaMark(
                        x: .value("Date", point.date),
                        yStart: .value("Floor", domain.lowerBound),
                        yEnd: .value("Average", point.value)
                    )
                    .foregroundStyle(
                        LinearGradient(
                            colors: [FittrTheme.accent.opacity(0.28), FittrTheme.accent.opacity(0.02)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .interpolationMethod(.monotone)
                    LineMark(
                        x: .value("Date", point.date),
                        y: .value("Average", point.value)
                    )
                    .foregroundStyle(FittrTheme.accent)
                    .interpolationMethod(.monotone)
                    .lineStyle(StrokeStyle(lineWidth: 2.5))
                }
                if let selectedPoint {
                    PointMark(
                        x: .value("Date", selectedPoint.date),
                        y: .value("Average", selectedPoint.value)
                    )
                    .foregroundStyle(FittrTheme.accent)
                    .symbolSize(110)
                }
            }
            if let selectedPoint {
                RuleMark(x: .value("Selected", selectedPoint.date))
                    .foregroundStyle(Color.secondary.opacity(0.6))
                    .lineStyle(StrokeStyle(lineWidth: 1))
            }
        }
        .chartXSelection(value: $selectedDate)
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: fillsHeight ? 8 : 4)) { _ in
                AxisGridLine().foregroundStyle(FittrTheme.hairline)
                AxisValueLabel(format: Self.axisDateFormat(for: points))
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: fillsHeight ? 6 : 5))
        }
        .chartYScale(domain: domain)
        // Belt and braces: nothing drawn in the plot can leave it.
        .chartPlotStyle { $0.clipped() }
        .frame(height: fillsHeight ? nil : 220)
        .frame(maxHeight: fillsHeight ? .infinity : nil)
        .accessibilityIdentifier("bodyWeight.chart")
    }

    @ViewBuilder
    private var trendLines: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let week = WorkoutMath.recentChangePerDay(points, days: 7) {
                Text("Last 7 days: \(gramsPerDay(week))")
            }
        }
        .font(.subheadline)
        .monospacedDigit()
    }

    // MARK: - Helpers

    /// Day and month while the chart covers months; month and year once it
    /// covers most of a year or more, where the day says nothing and a row of
    /// "1 Jan" labels would not say which January.
    static func axisDateFormat(for points: [DatedValue]) -> Date.FormatStyle {
        guard let first = points.first?.date, let last = points.last?.date,
              last.timeIntervalSince(first) > 300 * 86_400
        else { return .dateTime.month(.abbreviated).day() }
        return .dateTime.month(.abbreviated).year()
    }

    /// Average change per day across the time frame on screen, and how many
    /// days that covers. Measured between the 7-day averages at each end in
    /// both modes, so one heavy or light weigh-in at either end does not swing
    /// it, and switching mode does not change the figure.
    private var rangeRate: (kgPerDay: Double, days: Int)? {
        Self.rangeRate(of: weeklyAverage, from: rangeStart)
    }

    static func rangeRate(of average: [DatedValue], from rangeStart: Date?) -> (kgPerDay: Double, days: Int)? {
        let start = rangeStart.map { Calendar.current.startOfDay(for: $0) } ?? .distantPast
        let visible = average.filter { $0.date >= start }
        guard let first = visible.first, let last = visible.last,
              let perDay = WorkoutMath.changePerDay(from: first, to: last)
        else { return nil }
        let days = Int((last.date.timeIntervalSince(first.date) / 86_400).rounded())
        return days >= 1 ? (perDay, days) : nil
    }

    private func rateText(_ rate: (kgPerDay: Double, days: Int)) -> String {
        "\(gramsPerDay(rate.kgPerDay)) over \(rate.days) \(rate.days == 1 ? "day" : "days")"
    }

    private func gramsPerDay(_ kgPerDay: Double) -> String {
        let grams = (kgPerDay * 1000).rounded()
        return "\(grams > 0 ? "+" : grams < 0 ? "−" : "")\(Int(abs(grams))) g/day"
    }
}
