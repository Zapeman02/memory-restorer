import SwiftUI
import UniformTypeIdentifiers

struct StartView: View {
    @Environment(Library.self) private var library
    @State private var isPicking = false
    @State private var showsGuide = false

    var body: some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: "photo.stack.fill")
                .font(.system(size: 72))
                .foregroundStyle(.black)
                .frame(width: 148, height: 148)
                .background(Color.brand, in: .rect(cornerRadius: 36))
                .accessibilityHidden(true)
            Text("Your Snapchat memories, back together")
                .font(.largeTitle.bold())
                .multilineTextAlignment(.center)
                .padding(.top, 24)
            Text("With text, date and place. Your photos never leave this phone.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Spacer()
            CleanPrompt()
            Button("Add ZIP files") { isPicking = true }
                .buttonStyle(PrimaryButtonStyle())
            Button("How to get your files") { showsGuide = true }
                .font(.headline)
                .frame(minHeight: 44)
        }
        .padding(24)
        .filePicker(isPresented: $isPicking) { await library.add($0) }
        .sheet(isPresented: $showsGuide) { GuideView() }
    }
}

extension Library.OpenError {
    var title: LocalizedStringKey {
        switch self {
        case .notDeleted: "Could not delete"
        case .notMoved: "Some ZIP files could not be moved"
        case .missingHistory, .noMemories, .unreadable: "Could not rebuild"
        }
    }

    var message: LocalizedStringKey {
        switch self {
        case .missingHistory:
            "Open the first ZIP before the others, the one without a number at the end. It holds the dates and places."
        case .notDeleted:
            "Some ZIP files are still there and nothing in them is lost. Check that there is enough free space and try again."
        case .notMoved:
            "They are still in Files and work as before. Check that there is enough free space and try again."
        case .noMemories:
            "There are no memories in these files. Choose the ZIP files from Snapchat."
        case .unreadable:
            "The ZIP files are not complete, probably because the download stopped. Download them again."
        }
    }
}

struct LoadingView: View {
    let title: LocalizedStringKey

    @Environment(Library.self) private var library

    var body: some View {
        VStack(spacing: 16) {
            ProgressView(value: library.openedShare).tint(.brand)
            Text(title).font(.title2.bold()).multilineTextAlignment(.center)
            if library.downloadsZips {
                Text("Some ZIP files are in iCloud Drive and are downloaded first.")
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(24)
    }
}

struct SummaryView: View {
    @Environment(Library.self) private var library
    @State private var isPicking = false
    @State private var asksToMove = false

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Spacer()
            Text("Done!").font(.largeTitle.bold())
            row("photo.fill", "\(library.album.count { $0.kind == .photo }) photos ready")
            let videos = library.album.count { $0.kind == .video }
            if videos > 0 { row("video.fill", "\(videos) videos ready") }
            if !library.unsure.isEmpty {
                row("questionmark.circle.fill", "\(library.unsure.count) to check")
            }
            if let export = library.export {
                ForEach(library.imports.filter { !$0.isReadable }) { zip in
                    row("exclamationmark.triangle.fill",
                        "\(zip.name) is not complete (\(zip.size.formatted(.byteCount(style: .file)))). Download it again.")
                }
                if !export.missingParts.isEmpty {
                    row("exclamationmark.triangle.fill",
                        "ZIP number \(export.missingParts.map(String.init).joined(separator: ", ")) seems to be missing")
                }
                if export.rowsWithoutFile > 0 {
                    row("tray.full.fill", "\(export.rowsWithoutFile) memories are in other ZIP files or deleted from Snapchat")
                }
                if export.unknownFiles > 0 {
                    row("doc.fill", "\(export.unknownFiles) files could not be understood")
                }
            }
            Spacer()
            Button("Show my memories") { library.startBrowsing() }
                .buttonStyle(PrimaryButtonStyle())
            Button("Add ZIP files") { isPicking = true }
                .buttonStyle(SecondaryButtonStyle())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(24)
        .filePicker(isPresented: $isPicking) { await library.add($0) }
        .onAppear { asksToMove = library.hasZipsInFiles }
        .asksToDeleteFromFiles(isPresented: $asksToMove)
    }

    private func row(_ symbol: String, _ text: LocalizedStringKey) -> some View {
        Label { Text(text).font(.title3) } icon: { Image(systemName: symbol).frame(width: 32) }
    }
}
