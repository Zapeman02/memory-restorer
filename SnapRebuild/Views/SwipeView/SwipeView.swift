import SnapCore
import SwiftUI

struct SwipeView<Source: SwipeSource>: View {
    let source: Source
    /// Why each photo is suggested.
    let suggestions: [String: PhotoSuggestion]
    /// The photos that others are compared with.
    let better: [String: Source.Item]
    /// Fixed when the view opens, so the deck does not change while swiping.
    @State private var items: [Source.Item]
    @Environment(\.dismiss) private var dismiss
    @State private var index = 0
    @State private var offset = CGSize.zero
    @State private var steps: [Step] = []
    @State private var isLeaving = false
    /// The one to keep in a pair.
    @State private var marked: Source.Item.ID?

    private let threshold = 110.0

    /// What was decided, and what each item had before, so that undo puts it back where it was.
    private struct Step {
        let index: Int
        let changes: [(item: Source.Item, decision: Decision, earlier: Decision?)]
    }

    init(source: Source, items: [Source.Item], first: Source.Item? = nil, suggestions: [String: PhotoSuggestion] = [:],
         better: [String: Source.Item] = [:]) {
        self.source = source
        self.suggestions = suggestions
        self.better = better
        let start = items.firstIndex { $0.id == first?.id } ?? 0
        _items = State(initialValue: Array(items[start...] + items[..<start]))
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                if index < items.count {
                    cards
                    if other(than: items[index]) != nil {
                        Text(marked == nil ? "Tap a photo to mark it as the one to keep." : "The marked photo is kept.")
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
            if let other = other(than: items[index]) {
                Button("Mark the left one") { mark(items[index]) }
                Button("Mark the right one") { mark(other) }
            }
        }
        .accessibilityAction(named: "Keep") { choose(.keep) }
        .accessibilityAction(named: "Remove") { choose(.remove) }
        .accessibilityAction(named: "Maybe") { choose(.maybe) }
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
                if let other = other(than: item) { pair(item, other) } else { source.card(item, isActive: isTop) }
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

    /// The one it is compared with, unless that one has been removed.
    private func other(than item: Source.Item) -> Source.Item? {
        guard let id = suggestions[item.id]?.better, let other = better[id], source.decision(on: other) != .remove else { return nil }
        return other
    }

    /// The one that is probably worse is to the left.
    private func pair(_ item: Source.Item, _ other: Source.Item) -> some View {
        HStack(spacing: 4) {
            half(item)
            half(other)
        }
    }

    private func half(_ item: Source.Item) -> some View {
        let isMarked = marked == item.id
        return Color.clear
            .overlay { source.card(item, isActive: false).allowsHitTesting(false) }
            .clipped()
            .opacity(marked == nil || isMarked ? 1 : 0.35)
            .overlay {
                if isMarked { Rectangle().strokeBorder(Decision.keep.color, lineWidth: 6) }
            }
            .overlay(alignment: .bottom) {
                if isMarked {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 44)).foregroundStyle(.white, Decision.keep.color).padding(18)
                }
            }
            .contentShape(.rect)
            .onTapGesture { mark(item) }
    }

    private func mark(_ item: Source.Item) {
        withAnimation(.easeOut(duration: 0.15)) { marked = marked == item.id ? nil : item.id }
    }

    private func title(of decision: Decision) -> LocalizedStringKey {
        let isPair = index < items.count && other(than: items[index]) != nil
        return switch decision {
        case .keep: isPair ? "Keep both" : "Keep"
        case .remove: !isPair ? "Remove" : marked == nil ? "Remove both" : "Remove the other"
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
                if index < items.count, other(than: items[index]) != nil {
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
        guard decision != .maybe, let other = other(than: item) else { return decide([(item, decision)], leaving: decision) }
        decide([item, other].map { ($0, $0.id == marked ? .keep : decision) }, leaving: decision)
    }

    private func decide(_ changes: [(item: Source.Item, decision: Decision)], leaving direction: Decision) {
        guard index < items.count, !isLeaving else { return }
        isLeaving = true
        steps.append(Step(index: index, changes: changes.map { ($0.item, $0.decision, source.decision(on: $0.item)) }))
        withAnimation(.easeIn(duration: 0.2)) {
            offset = switch direction {
            case .keep: CGSize(width: 700, height: offset.height)
            case .remove: CGSize(width: -700, height: offset.height)
            case .maybe: CGSize(width: offset.width, height: -1100)
            }
        } completion: {
            // Not until the card is gone, since the pair on it depends on the decisions.
            for change in changes { source.decide(change.item, change.decision) }
            index += 1
            // The other one in a pair may come later, but it is already decided.
            let decided = Set(steps.flatMap(\.changes).map(\.item.id))
            while index < items.count, decided.contains(items[index].id) { index += 1 }
            offset = .zero
            marked = nil
            isLeaving = false
        }
    }

    private func undo() {
        guard !isLeaving, let step = steps.popLast() else { return }
        index = step.index
        marked = nil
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
