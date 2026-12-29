import SnapCore
import SwiftUI

/// Looks for bad photos, and opens those that were found.
struct SuggestionsSection<Source: SwipeSource>: View {
    let source: Source
    let suggested: [Source.Item]
    let open: () -> Void

    private var suggestions: Suggestions { source.suggestions }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Recommended photos", systemImage: "sparkles").font(.title3.bold())
            if let share = suggestions.share {
                Text("Looking through your photos. Keep the app open. You can go on swiping.").foregroundStyle(.secondary)
                ProgressView(value: share).tint(.brand)
                Button("Stop", action: suggestions.stop)
            } else {
                if !suggested.isEmpty {
                    Text("You see them one by one and swipe left to remove or right to keep. Nothing is removed by itself, and you do not have to go through the rest.").foregroundStyle(.secondary)
                    Button("Look at \(suggested.count) photos", action: open)
                        .buttonStyle(PrimaryButtonStyle())
                        .accessibilityIdentifier("open-suggestions")
                }
                if suggestions.unchecked > 0 { find } else if suggested.isEmpty {
                    Text("No bad photos left").foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 16))
    }

    @ViewBuilder
    private var find: some View {
        let button = Button("Check \(suggestions.unchecked) photos") { suggestions.find(in: source) }
            .accessibilityIdentifier("find-suggestions")
        if suggested.isEmpty {
            Text("Finds photos that are blurry, almost one colour, saved twice, nearly the same or screenshots. You decide what to remove.")
                .foregroundStyle(.secondary)
            button.buttonStyle(PrimaryButtonStyle())
        } else {
            button
        }
    }
}

extension PhotoFlaw {
    var title: LocalizedStringKey {
        switch self {
        case .blank: "Almost one colour"
        case .poor: "Blurry or unclear"
        case .similar: "Nearly the same as another"
        case .lacksText: "Also saved with text"
        case .utility: "Screenshot or document"
        }
    }
}
