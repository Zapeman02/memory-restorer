import SnapCore
import UIKit

/// Selects every photo between where a drag starts and where the finger is, and scrolls near the edges.
/// A drag that starts on a selected photo deselects instead, as in Photos.
@MainActor
final class DragSelection {
    /// Frames of the cells, in the scroll view's content. Those that are not visible can be outdated.
    var frames: [Memory.ID: CGRect] = [:]
    var visible: Set<Memory.ID> = []

    private static let edge = 110.0
    private var ids: [Memory.ID] = []
    private var positions: [Memory.ID: Int] = [:]
    private var base: Set<Memory.ID> = []
    private var start: Int?
    private var scrolling: Task<Void, Never>?

    func handle(_ pan: UIPanGestureRecognizer, memories: [Memory], selection: Set<Memory.ID>,
                update: @escaping (Set<Memory.ID>) -> Void) {
        guard let scrollView = pan.view.flatMap(Self.scrollView) else { return }
        switch pan.state {
        case .began:
            ids = memories.map(\.id)
            positions = Dictionary(uniqueKeysWithValues: ids.enumerated().map { ($1, $0) })
            base = selection
            start = position(at: pan.location(in: scrollView))
            extend(pan, scrollView, update)
            scrolling = Task { [weak self] in
                while !Task.isCancelled {
                    self?.scrollNearEdge(pan, scrollView, update)
                    try? await Task.sleep(for: .milliseconds(16))
                }
            }
        case .changed:
            extend(pan, scrollView, update)
        default:
            scrolling?.cancel()
            start = nil
        }
    }

    private func extend(_ pan: UIPanGestureRecognizer, _ scrollView: UIScrollView, _ update: (Set<Memory.ID>) -> Void) {
        guard let current = position(at: pan.location(in: scrollView)) else { return }
        let first = start ?? current
        start = first
        let dragged = ids[min(first, current)...max(first, current)]
        update(base.contains(ids[first]) ? base.subtracting(dragged) : base.union(dragged))
    }

    private func scrollNearEdge(_ pan: UIPanGestureRecognizer, _ scrollView: UIScrollView,
                                _ update: (Set<Memory.ID>) -> Void) {
        let y = pan.location(in: scrollView.superview).y - scrollView.frame.minY
        let top = scrollView.adjustedContentInset.top, bottom = scrollView.bounds.height - scrollView.adjustedContentInset.bottom
        var speed = 0.0
        if y < top + Self.edge { speed = (y - top - Self.edge) / 8 }
        if y > bottom - Self.edge { speed = (y - bottom + Self.edge) / 8 }
        guard speed != 0 else { return }
        let lowest = max(scrollView.contentSize.height + scrollView.adjustedContentInset.bottom - scrollView.bounds.height, -top)
        scrollView.contentOffset.y = min(max(scrollView.contentOffset.y + speed, -top), lowest)
        extend(pan, scrollView, update)
    }

    private func position(at point: CGPoint) -> Int? {
        visible.first { frames[$0]?.contains(point) == true }.flatMap { positions[$0] }
    }

    private static func scrollView(from view: UIView) -> UIScrollView? {
        if let scrollView = view as? UIScrollView { return scrollView }
        for child in view.subviews {
            if let found = scrollView(from: child) { return found }
        }
        return nil
    }
}
