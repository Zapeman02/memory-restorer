import CoreGraphics
import CoreML
import Foundation
import Vision

public enum PhotoFlaw: Sendable { case blank, poor, similar, utility }

/// What Apple's models on the phone say about a photo.
public struct PhotoReview: Codable, Sendable {
    /// Sharp photos are around 0.6 and blurry ones below -0.5. Plain but fine photos can be around -0.2.
    private static let poorScore: Float = -0.4

    let score: Float
    let isUtility: Bool
    let isBlank: Bool
    /// The photo right before, when they are nearly the same.
    let twin: String?

    /// `ids` are the photos that are left, oldest first. The best of several similar ones is not flawed for being similar.
    public static func flaws(of ids: [String], in reviews: [String: PhotoReview]) -> [String: PhotoFlaw] {
        var groups: [[(id: String, review: PhotoReview)]] = []
        for id in ids {
            guard let review = reviews[id] else { continue }
            if let twin = review.twin, groups.last?.last?.id == twin {
                groups[groups.count - 1].append((id, review))
            } else {
                groups.append([(id, review)])
            }
        }
        var flaws: [String: PhotoFlaw] = [:]
        for group in groups {
            let best = group.max { $0.review.score < $1.review.score }
            for (id, review) in group { flaws[id] = review.flaw ?? (id == best?.id ? nil : .similar) }
        }
        return flaws
    }

    private var flaw: PhotoFlaw? {
        if isBlank { return .blank }
        if isUtility { return .utility }
        return score < Self.poorScore ? .poor : nil
    }
}

/// Looks at photos one by one, oldest first, and compares each with the one before.
public struct PhotoReviewer {
    private static let maxDistance = 0.25
    private static let maxSeconds = 60.0

    private var scores = CalculateImageAestheticsScoresRequest()
    private var print = GenerateImageFeaturePrintRequest()
    private var previous: (id: String, date: Date, print: FeaturePrintObservation)?

    public init() {
        #if targetEnvironment(simulator)
        // The models only run on the processor there.
        let processor = MLComputeDevice.allComputeDevices.first { if case .cpu = $0 { true } else { false } }
        scores.setComputeDevice(processor, for: .main)
        print.setComputeDevice(processor, for: .main)
        #endif
    }

    public mutating func review(_ photo: CGImage, id: String, date: Date) async throws -> PhotoReview {
        let handler = ImageRequestHandler(photo)
        let scores = try await handler.perform(scores)
        let print = try await handler.perform(print)
        var twin: String?
        if let previous, date.timeIntervalSince(previous.date) <= Self.maxSeconds,
           try print.distance(to: previous.print) <= Self.maxDistance { twin = previous.id }
        previous = (id, date, print)
        return PhotoReview(score: scores.overallScore, isUtility: scores.isUtility, isBlank: Fingerprint(photo) == nil, twin: twin)
    }
}
