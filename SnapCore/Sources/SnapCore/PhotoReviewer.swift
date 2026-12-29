import CoreGraphics
import CoreML
import Foundation
import Vision

public enum PhotoFlaw: Sendable { case blank, poor, similar, lacksText, utility }

public struct PhotoSuggestion: Sendable {
    public let flaw: PhotoFlaw
    /// Another photo that is the same or nearly the same, and probably the one to keep.
    public let better: String?
}

public struct ReviewPicture: Sendable {
    let shown: CGImage
    /// Without the text, when there is one.
    let bare: CGImage?

    public init(shown: CGImage, bare: CGImage? = nil) {
        self.shown = shown
        self.bare = bare
    }
}

/// What Apple's models on the phone say about a photo.
public struct PhotoReview: Codable, Sendable {
    /// Sharp photos are around 0.6 and blurry ones below -0.5. Plain but fine photos can be around -0.2.
    private static let poorScore: Float = -0.4

    let score: Float
    let isUtility: Bool
    let isBlank: Bool
    let hasText: Bool
    /// An earlier photo that is the same or nearly the same, apart from the text.
    let twin: String?

    /// `ids` are the photos that are left, oldest first. The best of several similar ones is not flawed for being similar.
    /// One with text is better than one without, since the text can be hidden but not added.
    public static func suggestions(among ids: [String], in reviews: [String: PhotoReview]) -> [String: PhotoSuggestion] {
        var groups: [[(id: String, review: PhotoReview)]] = []
        var places: [String: Int] = [:]
        for id in ids {
            guard let review = reviews[id] else { continue }
            if let place = review.twin.flatMap({ places[$0] }) {
                groups[place].append((id, review))
                places[id] = place
            } else {
                places[id] = groups.count
                groups.append([(id, review)])
            }
        }
        var suggestions: [String: PhotoSuggestion] = [:]
        for group in groups {
            guard let best = group.max(by: { ($0.review.hasText ? 1 : 0, $0.review.score) < ($1.review.hasText ? 1 : 0, $1.review.score) }) else { continue }
            for (id, review) in group where id != best.id {
                let flaw = best.review.hasText && !review.hasText ? .lacksText : review.flaw ?? .similar
                suggestions[id] = PhotoSuggestion(flaw: flaw, better: best.id)
            }
            if let flaw = best.review.flaw { suggestions[best.id] = PhotoSuggestion(flaw: flaw, better: nil) }
        }
        return suggestions
    }

    private var flaw: PhotoFlaw? {
        if isBlank { return .blank }
        if isUtility { return .utility }
        return score < Self.poorScore ? .poor : nil
    }
}

/// Looks at photos one by one, oldest first, and compares each with those before.
public struct PhotoReviewer {
    private static let maxDistance = 0.25
    private static let maxSeconds = 60.0
    /// The same photo can be saved again a while later, with text.
    public static let maxSecondsForCopies = 86400.0

    private var scores = CalculateImageAestheticsScoresRequest()
    private var print = GenerateImageFeaturePrintRequest()
    private var previous: (id: String, date: Date, print: FeaturePrintObservation)?
    private var earlier: [(id: String, date: Date, fingerprint: Fingerprint)] = []

    public init() {
        #if targetEnvironment(simulator)
        // The models only run on the processor there.
        let processor = MLComputeDevice.allComputeDevices.first { if case .cpu = $0 { true } else { false } }
        scores.setComputeDevice(processor, for: .main)
        print.setComputeDevice(processor, for: .main)
        #endif
    }

    public mutating func review(_ picture: ReviewPicture, id: String, date: Date) async throws -> PhotoReview {
        let handler = ImageRequestHandler(picture.shown)
        let scores = try await handler.perform(scores)
        let bare = picture.bare ?? picture.shown
        let print = try await ImageRequestHandler(bare).perform(print)
        let fingerprint = Fingerprint(bare)
        earlier.removeAll { date.timeIntervalSince($0.date) > Self.maxSecondsForCopies }
        var twin = fingerprint.flatMap { fingerprint in earlier.last { $0.fingerprint.distance(to: fingerprint) != nil }?.id }
        if twin == nil, let previous, date.timeIntervalSince(previous.date) <= Self.maxSeconds,
           try print.distance(to: previous.print) <= Self.maxDistance { twin = previous.id }
        previous = (id, date, print)
        if let fingerprint { earlier.append((id, date, fingerprint)) }
        return PhotoReview(score: scores.overallScore, isUtility: scores.isUtility, isBlank: Fingerprint(picture.shown) == nil,
                           hasText: picture.bare != nil, twin: twin)
    }
}
