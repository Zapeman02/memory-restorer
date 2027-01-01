import SnapCore
import SwiftUI

struct SwipeView<Source: SwipeSource>: View {
    let source: Source
    /// Shown with how to swipe, until the first time it has been done.
    let note: LocalizedStringKey?
    @AppStorage("hasSwiped") private var hasSwiped = false
    /// Why each photo is suggested.
    let suggestions: [String: PhotoSuggestion]
    /// Similar photos that share a card, by the id of the first. The one that is probably best is last.
    let groups: [String: [Source.Item]]
    /// Fixed when the view opens, so the deck does not change while swiping.
    @State private var items: [Source.Item]
    @Environment(\.dismiss) private var dismiss
    @State private var index = 0
    @State private var offset = CGSize.zero
    @State private var steps: [Step] = []
    @State private var isLeaving = false
    /// The ones to keep in a group.
    @State private var marked: Set<Source.Item.ID> = []

    private let threshold = 110.0

    /// What was decided, and what each item had before, so that undo puts it back where it was.
    private struct Step {
        let index: Int
        let changes: [(item: Source.Item, decision: Decision, earlier: Decision?)]
    }

    init(source: Source, items: [Source.Item], first: Source.Item? = nil, note: LocalizedStringKey? = nil, suggestions: [String: PhotoSuggestion] = [:],
         groups: [String: [Source.Item]] = [:]) {
        self.source = source
        self.note = note
        self.suggestions = suggestions
        self.groups = groups
        let start = items.firstIndex { $0.id == first?.id } ?? 0
        _items = State(initialValue: Array(items[start...] + items[..<start]))
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                if index < items.count {
                    cards
                    if let group = groups[items[index].id] {
                        Text(hint(for: group))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    controls
                } else {
                    finished
                }
            }
            .padding(20)
            .navigationTitle(index < items.count ? Text("\(index + 1) of \(items.count)") : Text("Swipe"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
        .sensoryFeedback(.impact, trigger: steps.count)
        .sensoryFeedback(.selection, trigger: isDecided)
    }

    private var cards: some View {
        ZStack {
            // The next photos lie underneath, so they are loaded before they are needed.
            ForEach(items[index..<min(index + 3, items.count)].reversed()) { item in
                stacked(item)
            }
            if !hasSwiped, pull == 0, let note { help(note) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .gesture(
            DragGesture()
                .onChanged { offset = $0.translation }
                .onEnded { value in
                    if let decision = decision(for: value.translation),
                       distance(of: value.translation) > threshold || distance(of: value.predictedEndTranslation) > 300 {
                        choose(decision)
                    } else {
                        withAnimation(.spring) { offset = .zero }
                    }
                }
        )
        .accessibilityElement()
        .accessibilityIdentifier("card")
        .accessibilityLabel(Text(items[index].date, format: .dateTime.day().month(.wide).year()))
        .accessibilityValue(suggestions[items[index].id].map { Text($0.flaw.title) } ?? Text(verbatim: ""))
        .accessibilityActions {
            if let group = groups[items[index].id] {
                ForEach(Array(group.enumerated()), id: \.element.id) { place, item in
                    Button("Mark photo \(place + 1)") { mark(item, in: group) }
                }
            }
        }
        .accessibilityAction(named: "Keep") { choose(.keep) }
        .accessibilityAction(named: "Remove") { choose(.remove) }
        .accessibilityAction(named: "Maybe") { choose(.maybe) }
    }

    private func help(_ note: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("Swipe right to keep", systemImage: "arrow.right").foregroundStyle(Decision.keep.color)
            Label("Swipe left to remove", systemImage: "arrow.left").foregroundStyle(Decision.remove.color)
            Label("Swipe up if you are not sure", systemImage: "arrow.up").foregroundStyle(Decision.maybe.color)
            Text(note).font(.footnote).foregroundStyle(.secondary)
        }
        .font(.headline)
        .padding(20)
        .background(.regularMaterial, in: .rect(cornerRadius: 20))
        .padding(24)
        .allowsHitTesting(false)
    }

    private func stacked(_ item: Source.Item) -> some View {
        let isTop = item.id == items[index].id
        let place = items[index...].prefix(3).firstIndex { $0.id == item.id } ?? index
        // The cards behind move up as the top one is pulled away.
        let depth = max(Double(place - index) - pull, 0)
        return card(item, isTop: isTop)
            .overlay { if isTop { stamp } }
            .scaleEffect(1 - depth * 0.05)
            .offset(y: depth * 14)
            .offset(isTop ? offset : .zero)
            .rotationEffect(.degrees(isTop ? offset.width / 18 : 0), anchor: .bottom)
            .allowsHitTesting(isTop)
    }

    private func card(_ item: Source.Item, isTop: Bool) -> some View {
        Color(.secondarySystemBackground)
            .overlay {
                if let group = groups[item.id] { grid(group) } else { source.card(item, isActive: isTop) }
            }
            .overlay(alignment: .bottomLeading) {
                Text(item.date, format: .dateTime.day().month(.wide).year())
                    .font(.headline)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.regularMaterial, in: .capsule)
                    .padding(14)
            }
            .overlay(alignment: .topLeading) {
                if let suggestion = suggestions[item.id] {
                    Label(suggestion.flaw.title, systemImage: "sparkles")
                        .font(.subheadline.bold())
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(.regularMaterial, in: .capsule)
                        .padding(14)
                }
            }
            .clipShape(.rect(cornerRadius: 24))
    }

    private func grid(_ group: [Source.Item]) -> some View {
        let columns = group.count > 4 ? 3 : 2
        return VStack(spacing: 4) {
            ForEach(Array(stride(from: 0, to: group.count, by: columns)), id: \.self) { start in
                HStack(spacing: 4) {
                    ForEach(group[start..<min(start + columns, group.count)]) { tile($0, in: group) }
                }
            }
        }
    }

    private func tile(_ item: Source.Item, in group: [Source.Item]) -> some View {
        let isMarked = marked.contains(item.id)
        return Color.clear
            .overlay { source.card(item, isActive: false).allowsHitTesting(false) }
            .clipped()
            .opacity(marked.isEmpty || isMarked ? 1 : 0.35)
            .overlay {
                if isMarked { Rectangle().strokeBorder(Decision.keep.color, lineWidth: 6) }
            }
            .overlay(alignment: .bottom) {
                if isMarked {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 44)).foregroundStyle(.white, Decision.keep.color).padding(18)
                }
            }
            .contentShape(.rect)
            .onTapGesture { mark(item, in: group) }
    }

    /// Only one can be marked in a pair, since marking both is the same as keeping both.
    private func mark(_ item: Source.Item, in group: [Source.Item]) {
        withAnimation(.easeOut(duration: 0.15)) {
            if marked.contains(item.id) {
                marked.remove(item.id)
            } else {
                marked = group.count == 2 ? [item.id] : marked.union([item.id])
            }
        }
    }

    private func hint(for group: [Source.Item]) -> LocalizedStringKey {
        if group.count == 2 { return marked.isEmpty ? "Tap a photo to mark it as the one to keep." : "The marked photo is kept." }
        return marked.isEmpty ? "Tap the photos you want to keep." : "The marked photos are kept."
    }

    private func title(of decision: Decision) -> LocalizedStringKey {
        let count = index < items.count ? groups[items[index].id]?.count ?? 1 : 1
        return switch decision {
        case .keep: count == 1 ? "Keep" : count == 2 ? "Keep both" : "Keep all"
        case .remove where count == 1: "Remove"
        case .remove where marked.isEmpty: count == 2 ? "Remove both" : "Remove all"
        case .remove: count == 2 ? "Remove the other" : "Remove the others"
        case .maybe: "Maybe"
        }
    }

    /// How far the top card is towards a decision, between 0 and 1.
    private var pull: Double { decision(for: offset) == nil ? 0 : min(distance(of: offset) / threshold, 1) }
    private var isDecided: Bool { pull == 1 }

    /// Up means maybe, and only when the drag is more up than sideways. Down means nothing.
    private func decision(for drag: CGSize) -> Decision? {
        if abs(drag.width) >= abs(drag.height) { return drag.width > 0 ? .keep : .remove }
        return drag.height < 0 ? .maybe : nil
    }

    private func distance(of drag: CGSize) -> Double { max(abs(drag.width), abs(drag.height)) }

    private var stamp: some View {
        let decision = decision(for: offset) ?? .maybe
        return ZStack {
            RoundedRectangle(cornerRadius: 24).fill(decision.color.opacity(pull * 0.35))
            VStack(spacing: 12) {
                Image(systemName: decision.symbol)
                    .font(.system(size: 64, weight: .heavy))
                    .foregroundStyle(.white)
                    .frame(width: 128, height: 128)
                    .background(decision.color, in: .circle)
                if index < items.count, groups[items[index].id] != nil {
                    Text(title(of: decision))
                        .font(.headline)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(decision.color, in: .capsule)
                }
            }
                .scaleEffect(isDecided ? 1.15 : 0.5 + pull * 0.4)
                .rotationEffect(.degrees(isDecided || decision == .maybe ? 0 : decision == .keep ? -25 : 25))
                .opacity(pull)
                .animation(.spring(duration: 0.3, bounce: 0.55), value: isDecided)
        }
        .allowsHitTesting(false)
    }

    private var controls: some View {
        HStack(alignment: .top, spacing: 12) {
            control(for: .remove)
            control("Undo", "arrow.uturn.backward", .secondary, action: undo).disabled(steps.isEmpty)
            control(for: .maybe)
            control(for: .keep)
        }
    }

    private func control(for decision: Decision) -> some View {
        control(title(of: decision), decision.symbol, decision.color) { choose(decision) }
    }

    /// The text says what will happen.
    private func control(_ title: LocalizedStringKey, _ symbol: String, _ color: Color,
                         action: @escaping () -> Void) -> some View {
        VStack(spacing: 6) {
            Button(title, systemImage: symbol, action: action)
                .labelStyle(.iconOnly)
                .font(.title2.bold())
                .foregroundStyle(color)
                .frame(width: 68, height: 68)
                .background(Color(.secondarySystemBackground), in: .circle)
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .lineLimit(2, reservesSpace: true)
                .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity)
    }

    private var finished: some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: "checkmark.circle.fill").font(.system(size: 72)).foregroundStyle(.black, Color.brand)
            Text("All done").font(.title.bold())
            let changes = steps.flatMap(\.changes)
            Text("\(changes.count { $0.decision == .keep }) kept, \(changes.count { $0.decision == .remove }) removed, \(changes.count { $0.decision == .maybe }) maybe")
                .foregroundStyle(.secondary)
            RemovedStatistics(history: RemovalHistory(changes.filter { $0.decision == .remove }.map(\.item)), sizeTitle: Source.sizeTitle)
            Spacer()
            Button("Undo last") { undo() }.buttonStyle(SecondaryButtonStyle())
            Button("Done") { dismiss() }.buttonStyle(PrimaryButtonStyle())
        }
    }

    private func choose(_ decision: Decision) {
        guard index < items.count else { return }
        let item = items[index]
        guard let group = groups[item.id] else { return decide([(item, decision)], leaving: decision) }
        // The best one is not a maybe only because others are like it.
        let changed = decision == .maybe ? group.dropLast() : group[...]
        decide(changed.map { ($0, decision == .remove && marked.contains($0.id) ? .keep : decision) }, leaving: decision)
    }

    private func decide(_ changes: [(item: Source.Item, decision: Decision)], leaving direction: Decision) {
        guard index < items.count, !isLeaving else { return }
        isLeaving = true
        hasSwiped = true
        steps.append(Step(index: index, changes: changes.map { ($0.item, $0.decision, source.decision(on: $0.item)) }))
        withAnimation(.easeIn(duration: 0.2)) {
            offset = switch direction {
            case .keep: CGSize(width: 700, height: offset.height)
            case .remove: CGSize(width: -700, height: offset.height)
            case .maybe: CGSize(width: offset.width, height: -1100)
            }
        } completion: {
            for change in changes { source.decide(change.item, change.decision) }
            index += 1
            offset = .zero
            marked = []
            isLeaving = false
        }
    }

    private func undo() {
        guard !isLeaving, let step = steps.popLast() else { return }
        index = step.index
        marked = []
        for change in step.changes { source.decide(change.item, change.earlier) }
    }
}

private extension Decision {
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
