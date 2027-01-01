import SnapCore
import SwiftUI

/// Where swiping starts.
struct SwipeSetup<Source: SwipeSource, Removed: View>: View {
    let source: Source
    /// What happens to the ones that are removed.
    let note: LocalizedStringKey
    var isJoiningVideos = false
    @ViewBuilder let removedView: Removed

    @State private var filter = SwipeFilter()
    @State private var isFiltering = false
    @State private var deck: Deck?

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
            VStack(spacing: 12) {
                if let timeline = source.timeline { choices(timeline) }
                if source is Library { CleanPrompt() }
            }
            .padding(24)
        }
        .scrollBounceBehavior(.basedOnSize)
        .overlay {
            if source.timeline == nil { ContentUnavailableView("No photos here", systemImage: "photo") }
        }
        .fullScreenCover(item: $deck, onDismiss: arrange) { SwipeView(source: source, items: $0.items, note: note, suggestions: $0.suggestions, groups: $0.groups) }
        .onAppear { source.updateSuggestions() }
    }

    @ViewBuilder
    private func suggestionsRow(_ count: Int) -> some View {
        if let share = source.suggestions.share {
            RowLabel(title: Text("Analyzing"), symbol: "magnifyingglass", detail: Text(share, format: .percent.precision(.fractionLength(0))))
        } else if count > 0 {
            RowLabel(title: Text("Recommended photos"), symbol: "sparkles", detail: Text("\(count) to look at"))
        } else {
            RowLabel(title: Text("Find photos to remove"), symbol: "magnifyingglass", detail: Text("Blurry, doubles and screenshots"))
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
        let range = filter.range(in: timeline)
        let items = source.undecided(filter.kind, from: range.start, through: range.end)
        let suggested = suggested
        let hasSuggestions = !suggested.isEmpty || source.suggestions.unchecked > 0 || source.suggestions.share != nil
        if hasSuggestions {
            NavigationLink { SuggestionsView(source: source, suggested: suggested) { open(suggested) } } label: {
                suggestionsRow(suggested.count)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("open-recommended")
        }
        VStack(spacing: 16) {
            VStack(spacing: 2) {
                if hasSuggestions { Text("Or go through everything").font(.headline).foregroundStyle(.secondary) }
                Text("\(items.count) left to swipe").font(.largeTitle.bold())
            }
            Button("Start swiping") { deck = Deck(items: items) }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(items.isEmpty)
            if isJoiningVideos, filter.kind != .photo {
                Text("Videos appear here when the split ones are joined.").font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 20)
        Button { isFiltering = true } label: {
            RowLabel(title: Text("Filter"), symbol: "line.3.horizontal.decrease", detail: Text(filter.summary(in: timeline)))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("open-filter")
        .sheet(isPresented: $isFiltering) { SwipeFilterView(timeline: timeline, filter: $filter) }
        if !source.maybe.isEmpty {
            Button { deck = Deck(items: source.maybe) } label: {
                RowLabel(title: Text("Maybe (\(source.maybe.count))"), symbol: "questionmark", detail: Text("Swipe again"))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("open-maybe")
        }
        if !source.allRemoved.isEmpty {
            NavigationLink { removedView } label: { RowLabel(title: Text("Removed"), symbol: "trash") }
                .buttonStyle(.plain)
                .accessibilityIdentifier("open-removed")
        }
    }
}
