import AVFoundation
import SwiftUI
import UIKit

extension View {
    /// Plays at double speed while a finger is held on the right half.
    func fastForwards(_ player: AVPlayer?, labelAt top: Double = 16) -> some View { modifier(FastForward(player: player, top: top)) }
}

private struct FastForward: ViewModifier {
    let player: AVPlayer?
    let top: Double
    @State private var isFast = false

    func body(content: Content) -> some View {
        content
            .gesture(RightSideHold { isHeld in
                guard let player, isHeld ? player.rate > 0 : isFast else { return }
                player.rate = isHeld ? 2 : 1
                isFast = isHeld
            })
            .overlay(alignment: .top) {
                if isFast {
                    Label { Text(verbatim: "2x") } icon: { Image(systemName: "forward.fill") }
                        .font(.headline)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(.black.opacity(0.55), in: .capsule)
                        .padding(.top, top)
                        .allowsHitTesting(false)
                }
            }
            .animation(.easeOut(duration: 0.15), value: isFast)
            .sensoryFeedback(.impact, trigger: isFast) { _, isFast in isFast }
    }
}

private struct RightSideHold: UIGestureRecognizerRepresentable {
    let action: (Bool) -> Void

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let view = recognizer.view else { return false }
            return recognizer.location(in: view).x > view.bounds.midX
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let hold = UILongPressGestureRecognizer()
        hold.minimumPressDuration = 0.3
        hold.delegate = context.coordinator
        return hold
    }

    func handleUIGestureRecognizerAction(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        switch recognizer.state {
        case .began: action(true)
        case .ended, .cancelled, .failed: action(false)
        default: break
        }
    }
}
