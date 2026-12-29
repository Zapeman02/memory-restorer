import SnapCore
import SwiftUI
import UniformTypeIdentifiers

struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(.black)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(Color.brand, in: .rect(cornerRadius: 16))
            .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : 0.4)
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 16))
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

extension Color {
    static let brand = Color(red: 1, green: 0.84, blue: 0.04)
}

struct Thumbnail: View {
    let memory: Memory
    @Environment(Library.self) private var library
    @State private var image: UIImage?

    var body: some View {
        Color(.secondarySystemBackground)
            .overlay {
                if let image = image ?? library.thumbnails?.cached(memory) {
                    Image(uiImage: image).resizable().scaledToFill()
                }
            }
            .clipped()
            .overlay(alignment: .bottomLeading) {
                if memory.kind == .video { VideoMark() }
            }
            .contentShape(.rect)
            .task(id: memory.id) { image = await library.thumbnails?.load(memory) }
    }
}

struct VideoMark: View {
    var body: some View {
        Image(systemName: "play.fill")
            .font(.caption)
            .foregroundStyle(.white)
            .shadow(radius: 2)
            .padding(7)
    }
}

struct NoPhotoAccess: View {
    let reason: LocalizedStringKey

    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(spacing: 16) {
            ContentUnavailableView("No access to Photos", systemImage: "lock.fill", description: Text(reason))
            Button("Open Settings") { if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) } }
                .buttonStyle(PrimaryButtonStyle())
        }
    }
}

extension View {
    func filePicker(isPresented: Binding<Bool>, open: @escaping @MainActor ([URL]) async -> Void) -> some View {
        fileImporter(isPresented: isPresented, allowedContentTypes: [.zip], allowsMultipleSelection: true) { result in
            guard case .success(let urls) = result, !urls.isEmpty else { return }
            Task { await open(urls) }
        }
    }
}

/// How much was removed.
struct RemovedStatistics<Item: SwipeItem>: View {
    let items: [Item]
    /// Shows a title and an arrow, for when a tap opens the removed items.
    var isLink = false

    var body: some View {
        VStack(spacing: 14) {
            if isLink {
                HStack {
                    Label("Removed", systemImage: "trash").font(.headline)
                    Spacer()
                    Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.secondary)
                }
            }
            numbers
        }
        .padding(16)
        .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 16))
        .contentShape(.rect)
    }

    private var numbers: some View {
        HStack {
            value(Text(items.count { $0.kind == .photo }, format: .number), "Photos removed")
            value(Text(items.count { $0.kind == .video }, format: .number), "Videos removed")
            value(Text(items.reduce(Int64(0)) { $0 + $1.size }, format: .byteCount(style: .file)),
                  Item.self == Memory.self ? "Less to save" : "Size, about")
        }
    }

    private func value(_ number: Text, _ title: LocalizedStringKey) -> some View {
        VStack(spacing: 2) {
            number.font(.title2.bold()).monospacedDigit().minimumScaleFactor(0.6).lineLimit(1)
            Text(title).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}
