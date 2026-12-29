import SnapCore
import SwiftUI

struct SwipeView<Source: SwipeSource>: View {
    let source: Source
    /// Why each photo is suggested.
    let flaws: [String: PhotoFlaw]
    /// Fixed when the view opens, so the deck does not change while swiping.
    @State private var items: [Source.Item]
    @Environment(\.dismiss) private var dismiss
    @State private var index = 0
    @State private var offset = CGSize.zero
    @State private var choices: [Decision] = []
    /// What each item had before, so that undo puts it back where it was.
    @State private var earlier: [Decision?] = []

    private let threshold = 110.0

    init(source: Source, items: [Source.Item], first: Source.Item? = nil, flaws: [String: PhotoFlaw] = [:]) {
        self.source = source
        self.flaws = flaws
        let start = items.firstIndex { $0.id == first?.id } ?? 0
        _items = State(initialValue: Array(items[start...] + items[..<start]))
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                if index < items.count {
                    cards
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
        .sensoryFeedback(.impact, trigger: choices.count)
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
        .accessibilityValue(flaws[items[index].id].map { Text($0.title) } ?? Text(verbatim: ""))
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
                source.card(item, isActive: isTop)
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
                if let flaw = flaws[item.id] {
                    Label(flaw.title, systemImage: "sparkles")
                        .font(.subheadline.bold())
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(.regularMaterial, in: .capsule)
                        .padding(14)
                }
            }
            .clipShape(.rect(cornerRadius: 24))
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
            control("Remove", Decision.remove) { choose(.remove) }
            control("Undo", "arrow.uturn.backward", .secondary, action: undo).disabled(choices.isEmpty)
            control("Maybe", Decision.maybe) { choose(.maybe) }
            control("Keep", Decision.keep) { choose(.keep) }
        }
    }

    private func control(_ title: LocalizedStringKey, _ decision: Decision,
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
            RemovedStatistics(items: zip(items, choices).filter { $0.1 == .remove }.map(\.0))
            Spacer()
            Button("Undo last") { undo() }.buttonStyle(SecondaryButtonStyle())
            Button("Done") { dismiss() }.buttonStyle(PrimaryButtonStyle())
        }
    }

    private func choose(_ decision: Decision) {
        guard index < items.count, choices.count == index else { return }
        earlier.append(source.decision(on: items[index]))
        source.decide(items[index], decision)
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
        source.decide(items[index], earlier.removeLast())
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
