import SnapCore
import SwiftUI

/// Choose which dates to go through.
struct SwipeSetup<Source: SwipeSource, Removed: View>: View {
    let source: Source
    let explanation: LocalizedStringKey
    var isJoiningVideos = false
    @ViewBuilder let removedView: Removed

    @State private var start = Date.now
    @State private var end = Date.now
    @State private var deck: Deck?
    @State private var kind: MediaKind?

    private struct Deck: Identifiable {
        let id = UUID()
        let items: [Source.Item]
        var suggestions: [String: PhotoSuggestion] = [:]
        var groups: [String: [Source.Item]] = [:]
    }

    /// How many photos there is room for on one card.
    private let maxGroup = 6

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                TotalRemoved()
                if let timeline = source.timeline { choices(timeline) }
                if source is Library { CleanPrompt() }
            }
            .padding(24)
        }
        .scrollBounceBehavior(.basedOnSize)
        .overlay {
            if source.timeline == nil { ContentUnavailableView("No photos here", systemImage: "photo") }
        }
        .fullScreenCover(item: $deck, onDismiss: arrange) { SwipeView(source: source, items: $0.items, suggestions: $0.suggestions, groups: $0.groups) }
        .onAppear {
            source.updateSuggestions()
            guard let bounds = source.timeline?.bounds, start > bounds.upperBound || end > bounds.upperBound else { return }
            start = bounds.lowerBound
            end = bounds.upperBound
        }
    }

    private func arrange() {
        source.arrange()
        source.updateSuggestions()
    }

    private func open(_ suggested: [Source.Item]) {
        let found = source.suggestions.found
        let worse = Dictionary(grouping: suggested.filter { found[$0.id]?.better != nil }) { found[$0.id]?.better ?? "" }
        let best = source.reviewable.filter { worse[$0.id] != nil }
        var groups: [String: [Source.Item]] = [:]
        // Those on the card of another one, so that no photo is shown twice.
        var hidden = Set(best.map(\.id))
        for best in best {
            let group = Array((worse[best.id] ?? []).prefix(maxGroup - 1))
            guard let first = group.first else { continue }
            groups[first.id] = group + [best]
            // The ones there was no room for are suggested again next time.
            hidden.formUnion((worse[best.id] ?? []).dropFirst().map(\.id))
        }
        deck = Deck(items: suggested.filter { !hidden.contains($0.id) }, suggestions: found, groups: groups)
    }

    private var suggested: [Source.Item] {
        let found = source.suggestions.found
        return found.isEmpty ? [] : source.undecided(.photo, from: .distantPast, through: .distantFuture).filter { found[$0.id] != nil }
    }

    @ViewBuilder
    private func choices(_ timeline: Timeline) -> some View {
        let suggested = suggested
        SuggestionsSection(source: source, suggested: suggested) { open(suggested) }
        VStack(alignment: .leading, spacing: 4) {
            Text("Or go through everything").font(.title3.bold())
            Text(explanation).foregroundStyle(.secondary)
        }
        Picker("Show", selection: $kind) {
            Text("Everything").tag(MediaKind?.none)
            Text("Only photos").tag(MediaKind?.some(.photo))
            Text("Only videos").tag(MediaKind?.some(.video))
        }
        .pickerStyle(.segmented)
        ScrollView(.horizontal) {
            HStack {
                chip(Text("All"), from: timeline.bounds.lowerBound, to: timeline.bounds.upperBound, in: timeline.bounds)
                ForEach(timeline.years, id: \.start) { year in
                    chip(Text(year.start, format: .dateTime.year()), from: year.start, to: year.end - 1, in: timeline.bounds)
                }
            }
        }
        .scrollIndicators(.hidden)
        VStack(spacing: 12) {
            DatePicker("From", selection: $start, in: timeline.bounds, displayedComponents: .date)
            DatePicker("To", selection: $end, in: timeline.bounds, displayedComponents: .date)
        }
        .padding(16)
        .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 16))
        startButton
        if !source.maybe.isEmpty {
            Button { deck = Deck(items: source.maybe) } label: { maybeRow }
                .buttonStyle(.plain)
                .accessibilityIdentifier("open-maybe")
        }
        let history = source.allRemoved
        if !history.isEmpty {
            NavigationLink { removedView } label: { RemovedStatistics(history: history, sizeTitle: Source.sizeTitle, isLink: true) }
                .buttonStyle(.plain)
                .accessibilityIdentifier("open-removed")
        }
    }

    private var startButton: some View {
        let items = chosen
        return VStack(alignment: .leading, spacing: 12) {
            Text("\(items.count) left to swipe").font(.title2.bold())
            Button("Start") { deck = Deck(items: items) }
                .buttonStyle(SecondaryButtonStyle())
                .disabled(items.isEmpty)
            if isJoiningVideos, kind != .photo {
                Text("Videos appear here when the split ones are joined.").font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private var maybeRow: some View {
        HStack {
            Label("Maybe (\(source.maybe.count))", systemImage: "questionmark").font(.headline)
            Spacer()
            Text("Swipe again").foregroundStyle(.secondary)
            Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.secondary)
        }
        .padding(16)
        .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 16))
        .contentShape(.rect)
    }

    private var chosen: [Source.Item] {
        let calendar = Calendar.current
        let lastDay = calendar.dateInterval(of: .day, for: end)?.end ?? end
        return source.undecided(kind, from: calendar.startOfDay(for: start), through: lastDay - 1)
    }

    private func chip(_ title: Text, from first: Date, to last: Date, in bounds: ClosedRange<Date>) -> some View {
        let from = max(first, bounds.lowerBound), to = min(last, bounds.upperBound)
        let isChosen = start == from && end == to
        return Button {
            start = from
            end = to
        } label: {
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
