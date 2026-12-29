import SnapCore
import SwiftUI

extension Issue {
    var explanation: LocalizedStringKey {
        switch self {
        case .noHistoryRow: "Only the day is known"
        case .placeUnclear: "The place is unclear"
        case .overlayUnreadable: "Its text or drawing is missing"
        case .clipOrderUnclear: "The order of the clips is unclear"
        }
    }

    var question: LocalizedStringKey {
        switch self {
        case .noHistoryRow: "Snapchat did not include the time and place, only the day. Fill them in if you know them."
        case .placeUnclear: "Several memories have the same time but different places. Choose the right one if you know it."
        case .overlayUnreadable: "The text or drawing you added in Snapchat could not be opened. The rest is complete."
        case .clipOrderUnclear: "The order of the clips is unclear"
        }
    }
}
