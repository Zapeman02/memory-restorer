import SwiftUI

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
