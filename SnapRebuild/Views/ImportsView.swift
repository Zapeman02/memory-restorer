import SnapCore
import SwiftUI

/// Every ZIP in the app, including the ones that could not be opened.
struct ImportsView: View {
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var isPicking = false
    @State private var deleted: ImportedZip?
    @State private var asksToMove = false

    var body: some View {
        NavigationStack {
            List {
                if let export = library.export, library.hasZips { Section { coverage(export) } }
                Section {
                    ForEach(library.imports) { zip in
                        HStack(spacing: 14) {
                            Image(systemName: zip.isReadable ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                .foregroundStyle(zip.isReadable ? .green : .orange)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(zip.name).lineLimit(1).truncationMode(.middle)
                                Text(zip.size, format: .byteCount(style: .file)).font(.subheadline).foregroundStyle(.secondary)
                                if zip.isReadable {
                                    Text(zip.isInApp ? "In the app" : "In Files").font(.subheadline).foregroundStyle(.secondary)
                                } else {
                                    Text("Not complete. Download it again.").font(.subheadline).foregroundStyle(.orange)
                                }
                            }
                        }
                        .swipeActions {
                            Button("Remove") {
                                if zip.isInApp { deleted = zip } else { Task { await library.removeImport(zip) } }
                            }
                            .tint(.red)
                        }
                    }
                } footer: {
                    Text("Swipe left to remove a ZIP from the app. Those in Files stay there.")
                }
            }
            .overlay {
                if library.imports.isEmpty { ContentUnavailableView("No ZIP files", systemImage: "doc.zipper") }
            }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 12) {
                    Button("Add ZIP files") { isPicking = true }.buttonStyle(PrimaryButtonStyle())
                    if library.hasZipsInFiles {
                        Button("Delete from Files, keep in the app") { asksToMove = true }
                            .buttonStyle(SecondaryButtonStyle())
                    }
                }
                .padding(24)
            }
            .navigationTitle("Imported ZIP files")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
            .asksToDeleteFromFiles(isPresented: $asksToMove)
            .alert("Delete this ZIP file?", isPresented: Binding { deleted != nil } set: { if !$0 { deleted = nil } },
                   presenting: deleted) { zip in
                Button("Delete", role: .destructive) { Task { await library.removeImport(zip) } }
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                Text("It is only in the app, so what you have not saved from it is lost.")
            }
            .filePicker(isPresented: $isPicking) { await library.add($0) }
        }
    }

    /// The first ZIP lists every memory, but not how many ZIPs there are.
    @ViewBuilder
    private func coverage(_ export: SnapExport) -> some View {
        let found = export.memories.count, total = found + export.rowsWithoutFile
        VStack(alignment: .leading, spacing: 10) {
            Text("\(found) of \(total) memories found").font(.headline)
            ProgressView(value: Double(found), total: Double(max(total, 1))).tint(.brand)
            if !export.missingParts.isEmpty {
                Label("ZIP number \(export.missingParts.map(String.init).joined(separator: ", ")) seems to be missing",
                      systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            } else if export.rowsWithoutFile > 0 {
                Text("The rest may be in a ZIP you have not added, or deleted from Snapchat.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 6)
    }
}

extension View {
    func asksToDeleteFromFiles(isPresented: Binding<Bool>) -> some View {
        modifier(DeleteFromFilesAlert(isPresented: isPresented))
    }
}

private struct DeleteFromFilesAlert: ViewModifier {
    @Binding var isPresented: Bool

    @Environment(Library.self) private var library

    func body(content: Content) -> some View {
        content
            .alert("Delete the ZIP files from Files?", isPresented: $isPresented) {
                Button("Yes, delete from Files") { Task { await library.moveZipsIntoApp() } }
                Button("No, keep them in Files", role: .cancel) {}
            } message: {
                Text("They are copied into this app first, so nothing disappears here. They take up the same space until you have saved your memories. If you delete the app, they are gone.")
            }
    }
}
