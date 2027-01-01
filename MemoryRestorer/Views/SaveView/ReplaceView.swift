import SnapCore
import SwiftUI

/// Memories that Photos has in a version with less information, and what it lacks.
struct ReplaceView: View {
    let job: SaveJob
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List(job.replaceable) { item in
            HStack(spacing: 16) {
                Thumbnail(memory: item.memory).frame(width: 66, height: 88).clipShape(.rect(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.memory.date, format: .dateTime.day().month(.wide).year()).font(.headline)
                    Text("The one in Photos lacks: \(item.missing.names)").font(.subheadline).foregroundStyle(.secondary)
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 12) {
                Text("The better ones are saved and the old ones are removed. iOS asks first.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button("Replace \(job.replaceable.count)") {
                    guard let export = library.export else { return }
                    job.startReplacing(from: export)
                    dismiss()
                }
                .buttonStyle(PrimaryButtonStyle())
                Button("Keep the ones I have") {
                    job.keepOld()
                    dismiss()
                }
                .buttonStyle(SecondaryButtonStyle())
            }
            .padding(24)
            .background(.bar)
        }
        .navigationTitle("Better versions")
    }
}

extension Set<DuplicateFinder.Detail> {
    var names: String { sorted { $0.rawValue < $1.rawValue }.map(\.name).formatted(.list(type: .and)) }
}

private extension DuplicateFinder.Detail {
    var name: String {
        switch self {
        case .place: String(localized: "the place")
        case .date: String(localized: "the right date")
        case .text: String(localized: "the text")
        case .sound: String(localized: "the sound")
        case .resolution: String(localized: "full resolution")
        }
    }
}
