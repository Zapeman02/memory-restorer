import SnapCore
import SwiftUI

/// Which photos and videos to go through.
struct SwipeFilter: Equatable {
    var kind: MediaKind?
    /// Nil means every date.
    var dates: ClosedRange<Date>?

    /// Whole days.
    func range(in timeline: Timeline) -> (start: Date, end: Date) {
        let calendar = Calendar.current
        let dates = dates ?? timeline.bounds
        let lastDay = calendar.dateInterval(of: .day, for: dates.upperBound)?.end ?? dates.upperBound
        return (calendar.startOfDay(for: dates.lowerBound), lastDay - 1)
    }

    func summary(in timeline: Timeline) -> String {
        var parts: [String] = []
        if let dates {
            if let year = timeline.years.first(where: { timeline.range(of: $0) == dates }) {
                parts.append(year.start.formatted(.dateTime.year()))
            } else {
                parts.append((dates.lowerBound..<dates.upperBound).formatted(date: .abbreviated, time: .omitted))
            }
        }
        switch kind {
        case .photo: parts.append(String(localized: "Only photos"))
        case .video: parts.append(String(localized: "Only videos"))
        case nil: break
        }
        return parts.isEmpty ? String(localized: "Everything") : parts.joined(separator: ", ")
    }
}

extension Timeline {
    /// The part of a year that has something in it.
    func range(of year: DateInterval) -> ClosedRange<Date> {
        max(year.start, bounds.lowerBound)...min(year.end - 1, bounds.upperBound)
    }
}

struct SwipeFilterView: View {
    let timeline: Timeline
    @Binding var filter: SwipeFilter
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    Picker("Show", selection: $filter.kind) {
                        Text("Everything").tag(MediaKind?.none)
                        Text("Only photos").tag(MediaKind?.some(.photo))
                        Text("Only videos").tag(MediaKind?.some(.video))
                    }
                    .pickerStyle(.segmented)
                    ScrollView(.horizontal) {
                        HStack {
                            chip(Text("All"), nil)
                            ForEach(timeline.years, id: \.start) { year in
                                chip(Text(year.start, format: .dateTime.year()), timeline.range(of: year))
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                    VStack(spacing: 12) {
                        DatePicker("From", selection: start, in: timeline.bounds, displayedComponents: .date)
                        DatePicker("To", selection: end, in: timeline.bounds, displayedComponents: .date)
                    }
                    .padding(16)
                    .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 16))
                }
                .padding(24)
            }
            .navigationTitle("Filter")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }

    private var dates: ClosedRange<Date> { filter.dates ?? timeline.bounds }

    /// Moving one past the other moves both.
    private var start: Binding<Date> {
        Binding { dates.lowerBound } set: { filter.dates = $0...max($0, dates.upperBound) }
    }

    private var end: Binding<Date> {
        Binding { dates.upperBound } set: { filter.dates = min($0, dates.lowerBound)...$0 }
    }

    private func chip(_ title: Text, _ range: ClosedRange<Date>?) -> some View {
        let isChosen = filter.dates == range
        return Button { filter.dates = range } label: {
            title
                .font(.headline)
                .foregroundStyle(isChosen ? .black : .primary)
                .padding(.horizontal, 18)
                .frame(minHeight: 44)
                .background(isChosen ? Color.brand : Color(.secondarySystemBackground), in: .capsule)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}
