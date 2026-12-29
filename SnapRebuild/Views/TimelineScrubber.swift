import SnapCore
import SwiftUI

/// Drag along the right edge to travel through the years.
struct TimelineScrubber: View {
    let memories: [Memory]
    let progress: Double
    let jump: (Memory) -> Void

    @State private var dragProgress: Double?
    @State private var target: Memory?
    @State private var years: [YearMark] = []
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    private struct YearMark {
        let year: Int
        /// Position on the track, between 0 and 1.
        let share: Double
    }

    private static let handleHeight = 52.0

    var body: some View {
        GeometryReader { geometry in
            let track = max(geometry.size.height - Self.handleHeight, 1)
            ZStack(alignment: .topTrailing) {
                ForEach(Array(visibleYears(on: track).enumerated()), id: \.element.year) { index, mark in
                    Text(verbatim: String(mark.year))
                        .font(.caption.bold())
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(.regularMaterial, in: .capsule)
                        .offset(x: isDragging ? -44 : 70, y: mark.share * track + Self.handleHeight / 2 - 12)
                        .opacity(isDragging ? 1 : 0)
                        .animation(spring.delay(Double(index) * 0.015), value: isDragging)
                }
                .accessibilityHidden(true)
                handle
                    .offset(y: (dragProgress ?? progress) * track)
                    .gesture(drag(track: track))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        }
        .frame(width: 220)
        .padding(.vertical, 8)
        .sensoryFeedback(trigger: target.map { Calendar.current.dateComponents([.year, .month], from: $0.date) }) { old, new in
            guard let old, let new else { return nil }
            return old.year == new.year ? .impact(weight: .light, intensity: 0.7) : .impact(weight: .medium, intensity: 0.9)
        }
        .opacity(memories.count > 12 ? 1 : 0)
        .onChange(of: [memories.first?.id, memories.last?.id, String(memories.count)], initial: true) { findYears() }
    }

    private var handle: some View {
        Image(systemName: "chevron.up.chevron.down")
            .font(.footnote.bold())
            .frame(width: 30, height: Self.handleHeight)
            .background(.regularMaterial, in: .capsule)
            .shadow(color: .black.opacity(0.2), radius: 4)
            .padding(.leading, 14)
            .padding(.trailing, 4)
            .contentShape(.rect)
            .overlay(alignment: .trailing) {
                if let target {
                    Text(target.date, format: .dateTime.month(.wide).year())
                        .font(.headline)
                        .foregroundStyle(.black)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(Color.brand, in: .capsule)
                        .fixedSize()
                        .offset(x: -112)
                        .transition(.offset(x: 160).combined(with: .opacity))
                }
            }
            .animation(spring, value: target == nil)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Timeline")
        .accessibilityIdentifier("timeline")
        .accessibilityValue(memory(at: progress).map { Text($0.date, format: .dateTime.month(.wide).year()) } ?? Text(verbatim: ""))
        .accessibilityAdjustableAction { direction in
            let step = direction == .increment ? 0.05 : -0.05
            if let memory = memory(at: progress + step) { jump(memory) }
        }
    }

    private func drag(track: Double) -> some Gesture {
        DragGesture(minimumDistance: 1)
            .onChanged { value in
                let start = dragProgress == nil ? progress : (dragProgress ?? 0) - lastTranslation / track
                let next = min(max(start + value.translation.height / track, 0), 1)
                lastTranslation = value.translation.height
                dragProgress = next
                guard let memory = memory(at: next), memory.id != target?.id else { return }
                target = memory
                jump(memory)
            }
            .onEnded { _ in
                dragProgress = nil
                target = nil
                lastTranslation = 0
            }
    }

    @State private var lastTranslation = 0.0

    private func memory(at progress: Double) -> Memory? {
        guard !memories.isEmpty else { return nil }
        return memories[Int((min(max(progress, 0), 1) * Double(memories.count - 1)).rounded())]
    }

    private var isDragging: Bool { dragProgress != nil }

    private var spring: Animation { reducesMotion ? .default : .spring(duration: 0.4, bounce: 0.4) }

    private func findYears() {
        var marks: [YearMark] = []
        for (index, memory) in memories.enumerated() {
            let year = Calendar.current.component(.year, from: memory.date)
            guard year != marks.last?.year else { continue }
            marks.append(YearMark(year: year, share: Double(index) / Double(max(memories.count - 1, 1))))
        }
        years = marks
    }

    /// Leaves out years that would overlap the one above.
    private func visibleYears(on track: Double) -> [YearMark] {
        years.reduce(into: []) { shown, mark in
            if (mark.share - (shown.last?.share ?? -1)) * track >= 28 { shown.append(mark) }
        }
    }
}
