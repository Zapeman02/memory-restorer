import SnapCore
import SwiftUI

/// Choose which dates to go through.
struct SwipeStartView: View {
    @Environment(Library.self) private var library
    @State private var start = Date.now
    @State private var end = Date.now
    @State private var deck: Deck?
    @State private var kind: MediaKind?

    private struct Deck: Identifiable {
        let id = UUID()
        let memories: [Memory]
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 20) {
                Text("Swipe right to keep, left to remove and up if you are not sure. Removed photos are not saved.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Picker("Show", selection: $kind) {
                    Text("Everything").tag(MediaKind?.none)
                    Text("Only photos").tag(MediaKind?.some(.photo))
                    Text("Only videos").tag(MediaKind?.some(.video))
                }
                .pickerStyle(.segmented)
                ScrollView(.horizontal) {
                    HStack {
                        chip(Text("All"), from: bounds.lowerBound, to: bounds.upperBound)
                        ForEach(years, id: \.start) { year in
                            chip(Text(year.start, format: .dateTime.year()), from: year.start, to: year.end - 1)
                        }
                    }
                }
                .scrollIndicators(.hidden)
                VStack(spacing: 12) {
                    DatePicker("From", selection: $start, in: bounds, displayedComponents: .date)
                    DatePicker("To", selection: $end, in: bounds, displayedComponents: .date)
                }
                .padding(16)
                .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 16))
                if !library.maybe.isEmpty {
                    Button { deck = Deck(memories: library.maybe) } label: { maybeRow }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("open-maybe")
                }
                if !library.removed.isEmpty {
                    NavigationLink { RemovedView() } label: { RemovedStatistics(memories: library.removed, isLink: true) }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("open-removed")
                }
                Spacer()
                let memories = chosen
                Text("\(memories.count) left to swipe").font(.title2.bold())
                Button("Start") { deck = Deck(memories: memories) }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(memories.isEmpty)
                if library.joinedShare != nil, kind != .photo {
                    Text("Videos appear here when the split ones are joined.").font(.footnote).foregroundStyle(.secondary)
                }
            }
            .padding(24)
            .opacity(hasPhotos ? 1 : 0)
            .overlay {
                if !hasPhotos { ContentUnavailableView("No photos here", systemImage: "photo") }
            }
            .navigationTitle("Swipe")
            .navigationBarTitleDisplayMode(.inline)
            .fullScreenCover(item: $deck, onDismiss: library.arrange) { SwipeView(memories: $0.memories) }
        }
        .onAppear {
            guard start > bounds.upperBound || end > bounds.upperBound else { return }
            start = bounds.lowerBound
            end = bounds.upperBound
        }
    }

    private var maybeRow: some View {
        HStack {
            Label("Maybe (\(library.maybe.count))", systemImage: "questionmark").font(.headline)
            Spacer()
            Text("Swipe again").foregroundStyle(.secondary)
            Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.secondary)
        }
        .padding(16)
        .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 16))
        .contentShape(.rect)
    }

    private var hasPhotos: Bool { !(library.album + library.unsure + library.removed).isEmpty }

    private var chosen: [Memory] {
        let calendar = Calendar.current
        let lastDay = calendar.dateInterval(of: .day, for: end)?.end ?? end
        return library.undecided(kind, from: calendar.startOfDay(for: start), through: lastDay - 1)
    }

    private var bounds: ClosedRange<Date> {
        let dates = (library.album + library.unsure + library.removed).map(\.date)
        guard let first = dates.min(), let last = dates.max() else { return Date.distantPast...Date.distantPast }
        return first...last
    }

    private var years: [DateInterval] {
        let calendar = Calendar.current
        let years = Set((library.album + library.unsure).compactMap { calendar.dateInterval(of: .year, for: $0.date) })
        return years.sorted { $0.start > $1.start }
    }

    private func chip(_ title: Text, from first: Date, to last: Date) -> some View {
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

struct SwipeView: View {
    /// Fixed when the view opens, so the deck does not change while swiping.
    @State private var memories: [Memory]
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var index = 0
    @State private var offset = CGSize.zero
    @State private var choices: [Library.Decision] = []
    /// What each memory had before, so that undo puts it back where it was.
    @State private var earlier: [Library.Decision?] = []

    private static let threshold = 110.0

    init(memories: [Memory], first: Memory? = nil) {
        let start = memories.firstIndex { $0.id == first?.id } ?? 0
        _memories = State(initialValue: Array(memories[start...] + memories[..<start]))
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                if index < memories.count {
                    cards
                    controls
                } else {
                    finished
                }
            }
            .padding(20)
            .navigationTitle(index < memories.count ? Text("\(index + 1) of \(memories.count)") : Text("Swipe"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
        .sensoryFeedback(.impact, trigger: choices.count)
        .sensoryFeedback(.selection, trigger: isDecided)
    }

    private var cards: some View {
        ZStack {
            // The next photos lie underneath, so they are loaded before they are needed.
            ForEach(memories[index..<min(index + 3, memories.count)].reversed()) { memory in
                stacked(memory)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .gesture(
            DragGesture()
                .onChanged { offset = $0.translation }
                .onEnded { value in
                    if let decision = decision(for: value.translation),
                       distance(of: value.translation) > Self.threshold || distance(of: value.predictedEndTranslation) > 300 {
                        choose(decision)
                    } else {
                        withAnimation(.spring) { offset = .zero }
                    }
                }
        )
        .accessibilityElement()
        .accessibilityIdentifier("card")
        .accessibilityLabel(Text(memories[index].date, format: .dateTime.day().month(.wide).year()))
        .accessibilityAction(named: "Keep") { choose(.keep) }
        .accessibilityAction(named: "Remove") { choose(.remove) }
        .accessibilityAction(named: "Maybe") { choose(.maybe) }
    }

    private func stacked(_ memory: Memory) -> some View {
        let isTop = memory.id == memories[index].id
        let place = memories[index...].prefix(3).firstIndex { $0.id == memory.id } ?? index
        // The cards behind move up as the top one is pulled away.
        let depth = max(Double(place - index) - pull, 0)
        return card(memory, isTop: isTop)
            .overlay { if isTop { stamp } }
            .scaleEffect(1 - depth * 0.05)
            .offset(y: depth * 14)
            .offset(isTop ? offset : .zero)
            .rotationEffect(.degrees(isTop ? offset.width / 18 : 0), anchor: .bottom)
            .allowsHitTesting(isTop)
    }

    private func card(_ memory: Memory, isTop: Bool) -> some View {
        Color(.secondarySystemBackground)
            .overlay {
                if memory.kind == .video {
                    VideoPlayerView(memory: memory, isActive: isTop, maxPixels: 1600, isFullScreen: false)
                } else {
                    StillPicture(memory: memory, maxPixels: 1600)
                }
            }
            .overlay(alignment: .bottomLeading) {
                Text(memory.date, format: .dateTime.day().month(.wide).year())
                    .font(.headline)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.regularMaterial, in: .capsule)
                    .padding(14)
            }
            .clipShape(.rect(cornerRadius: 24))
    }

    /// How far the top card is towards a decision, between 0 and 1.
    private var pull: Double { decision(for: offset) == nil ? 0 : min(distance(of: offset) / Self.threshold, 1) }
    private var isDecided: Bool { pull == 1 }

    /// Up means maybe, and only when the drag is more up than sideways. Down means nothing.
    private func decision(for drag: CGSize) -> Library.Decision? {
        if abs(drag.width) >= abs(drag.height) { return drag.width > 0 ? .keep : .remove }
        return drag.height < 0 ? .maybe : nil
    }

    private func distance(of drag: CGSize) -> Double { max(abs(drag.width), abs(drag.height)) }

    private var stamp: some View {
        let decision = decision(for: offset) ?? .maybe
        return ZStack {
            RoundedRectangle(cornerRadius: 24).fill(decision.color.opacity(pull * 0.35))
            Image(systemName: decision.symbol)
                .font(.system(size: 64, weight: .heavy))
                .foregroundStyle(.white)
                .frame(width: 128, height: 128)
                .background(decision.color, in: .circle)
                .scaleEffect(isDecided ? 1.15 : 0.5 + pull * 0.4)
                .rotationEffect(.degrees(isDecided || decision == .maybe ? 0 : decision == .keep ? -25 : 25))
                .opacity(pull)
                .animation(.spring(duration: 0.3, bounce: 0.55), value: isDecided)
        }
        .allowsHitTesting(false)
    }

    private var controls: some View {
        HStack(spacing: 20) {
            control("Remove", Library.Decision.remove) { choose(.remove) }
            control("Undo", "arrow.uturn.backward", .secondary, action: undo).disabled(choices.isEmpty)
            control("Maybe", Library.Decision.maybe) { choose(.maybe) }
            control("Keep", Library.Decision.keep) { choose(.keep) }
        }
    }

    private func control(_ title: LocalizedStringKey, _ decision: Library.Decision,
                         action: @escaping () -> Void) -> some View {
        control(title, decision.symbol, decision.color, action: action)
    }

    private func control(_ title: LocalizedStringKey, _ symbol: String, _ color: Color,
                         action: @escaping () -> Void) -> some View {
        Button(title, systemImage: symbol, action: action)
            .labelStyle(.iconOnly)
            .font(.title2.bold())
            .foregroundStyle(color)
            .frame(width: 68, height: 68)
            .background(Color(.secondarySystemBackground), in: .circle)
    }

    private var finished: some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: "checkmark.circle.fill").font(.system(size: 72)).foregroundStyle(.black, Color.brand)
            Text("All done").font(.title.bold())
            Text("\(choices.count { $0 == .keep }) kept, \(choices.count { $0 == .remove }) removed, \(choices.count { $0 == .maybe }) maybe")
                .foregroundStyle(.secondary)
            RemovedStatistics(memories: zip(memories, choices).filter { $0.1 == .remove }.map(\.0))
            Spacer()
            Button("Undo last") { undo() }.buttonStyle(SecondaryButtonStyle())
            Button("Done") { dismiss() }.buttonStyle(PrimaryButtonStyle())
        }
    }

    private func choose(_ decision: Library.Decision) {
        guard index < memories.count, choices.count == index else { return }
        earlier.append(library.decision(on: memories[index]))
        library.decide(memories[index], decision)
        choices.append(decision)
        withAnimation(.easeIn(duration: 0.2)) {
            offset = switch decision {
            case .keep: CGSize(width: 700, height: offset.height)
            case .remove: CGSize(width: -700, height: offset.height)
            case .maybe: CGSize(width: offset.width, height: -1100)
            }
        } completion: {
            index += 1
            offset = .zero
        }
    }

    private func undo() {
        guard choices.count == index, index > 0 else { return }
        index -= 1
        choices.removeLast()
        library.decide(memories[index], earlier.removeLast())
    }
}

private extension Library.Decision {
    var symbol: String {
        switch self {
        case .keep: "checkmark"
        case .remove: "xmark"
        case .maybe: "questionmark"
        }
    }

    var color: Color {
        switch self {
        case .keep: .green
        case .remove: .red
        case .maybe: .orange
        }
    }
}

/// The removed photos. Opening one lets the user swipe through them again.
struct RemovedView: View {
    @Environment(Library.self) private var library
    @State private var opened: Memory?
    @State private var asksToEmpty = false

    var body: some View {
        ScrollView {
            if !library.removed.isEmpty { RemovedStatistics(memories: library.removed).padding(16) }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 3), spacing: 2) {
                ForEach(library.removed) { memory in
                    Button { opened = memory } label: {
                        Thumbnail(memory: memory).aspectRatio(3 / 4, contentMode: .fit)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(memory.date, format: .dateTime.day().month(.wide).year()))
                    .accessibilityIdentifier("removed")
                }
            }
            Text("Tap one to look again. Swipe right to put it back.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(24)
        }
        .overlay {
            if library.removed.isEmpty { ContentUnavailableView("Nothing removed", systemImage: "trash") }
        }
        .navigationTitle("Removed")
        .toolbar {
            Button("Empty") { asksToEmpty = true }.disabled(library.removed.isEmpty)
        }
        .alert("Delete \(library.removed.count) memories for good?", isPresented: $asksToEmpty) {
            Button("Delete", role: .destructive, action: library.emptyRemoved)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("They disappear from the app and cannot be put back. Copies in Photos are not touched. The space they take in the ZIP files is freed when you delete the ZIP files.")
        }
        .fullScreenCover(item: $opened, onDismiss: library.arrange) { SwipeView(memories: library.removed, first: $0) }
    }
}
