import SnapCore
import SwiftUI

/// Looks for bad photos, and opens those that were found.
struct SuggestionsView<Source: SwipeSource>: View {
    let source: Source
    let suggested: [Source.Item]
    let open: () -> Void

    private var suggestions: Suggestions { source.suggestions }

    var body: some View {
        ScrollView {
            content.padding(24)
        }
        .scrollBounceBehavior(.basedOnSize)
        .navigationTitle("Recommended photos")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var content: some View {
        VStack(spacing: 16) {
            if let share = suggestions.share {
                header("magnifyingglass", Text("Analyzing"), Text("This can take a while. Keep the app open. You can go on swiping."))
                ProgressView(value: share).tint(.brand)
                Button("Stop", action: suggestions.stop).buttonStyle(SecondaryButtonStyle())
            } else if !suggested.isEmpty {
                header("sparkles", Text("\(suggested.count) photos found"), Text("Swipe through them and choose what to remove. Nothing is removed by itself."))
                Button("Start swiping", action: open)
                    .buttonStyle(PrimaryButtonStyle())
                    .accessibilityIdentifier("open-suggestions")
                if suggestions.unchecked > 0 {
                    Button("Analyze \(suggestions.unchecked) more photos", action: find)
                        .buttonStyle(SecondaryButtonStyle())
                        .accessibilityIdentifier("find-suggestions")
                }
            } else if suggestions.unchecked > 0 {
                header("magnifyingglass", Text("Find photos to remove"),
                       Text("The app first analyzes \(suggestions.unchecked) photos to find blurry ones, doubles, screenshots and those of almost one colour. Then you choose what to remove."))
                Button("Analyze", action: find)
                    .buttonStyle(PrimaryButtonStyle())
                    .accessibilityIdentifier("find-suggestions")
            } else {
                header("checkmark", Text("No bad photos left"), nil)
            }
        }
    }

    private func find() { suggestions.find(in: source) }

    private func header(_ symbol: String, _ title: Text, _ detail: Text?) -> some View {
        VStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 44)).foregroundStyle(Color.brand)
            title.font(.title.bold())
            detail?.foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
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
