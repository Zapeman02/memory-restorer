import SwiftUI

/// Lets the user log in on Snapchat's own page and download the ZIPs straight into the app.
struct DownloadView: View {
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var asksToStop = false

    private let files = PageFiles.shared
    private let downloader = SnapchatDownloader.shared

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if downloader.downloads.isEmpty { hint }
                SnapchatBrowser()
                if !missing.isEmpty, !downloader.waitsForSpace || downloader.finished.isEmpty { downloadAll }
                if !downloader.downloads.isEmpty { downloads }
            }
            .navigationTitle(files.host)
            .navigationBarTitleDisplayMode(.inline)
            .task { await files.watch() }
            // The next download can only be started while the app is open.
            .onChange(of: downloader.isDownloading, initial: true) { UIApplication.shared.isIdleTimerDisabled = downloader.isDownloading }
            .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
                ToolbarItem {
                    Menu("More", systemImage: "ellipsis") {
                        Button("Reload", systemImage: "arrow.clockwise") { SnapchatBrowser.goToStart() }
                        Button("Log out from Snapchat", systemImage: "rectangle.portrait.and.arrow.right", action: { Task { await SnapchatBrowser.logOut() } })
                    }
                }
            }
        }
    }

    private var downloadAll: some View {
        let title: LocalizedStringKey = if downloader.waitsForSpace { "Download the next \(missing.count)" }
            else if !downloader.failed.isEmpty { "Download \(missing.count) again" }
            else { "Download all \(missing.count)" }
        return VStack(spacing: 12) {
            if downloader.downloads.isEmpty { FreeSpaceView(zips: missing.count) }
            Button(title) {
                Task { await files.download(missing) }
            }
            .buttonStyle(PrimaryButtonStyle())
        }
        .padding(16)
    }

    /// Already in the app or on the way.
    private var here: Set<String> {
        let failed = Set(downloader.failed.map(\.name))
        return Set(downloader.downloads.map(\.name).filter { !failed.contains($0) } + library.imports.filter(\.isReadable).map(\.name))
    }

    private var missing: [String] { files.newest.filter { !here.contains($0) } }

    private var hint: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Log in, open My Data and tap Download all.").font(.subheadline.bold())
            Text("Use your password. Tap the key above the keyboard to fill it in. Passkeys do not work here. This app never reads what you type.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
    }

    private var downloads: some View {
        VStack(spacing: 12) {
            if downloader.isDownloading {
                Button("Stop all downloads", role: .destructive) { asksToStop = true }
                    .buttonStyle(SecondaryButtonStyle())
                    .foregroundStyle(.red)
                    .alert("Stop all downloads?", isPresented: $asksToStop) {
                        Button("Stop", role: .destructive) {
                            downloader.stopAll()
                        }
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        Text("Those that are finished are kept. The others start over next time.")
                    }
            }
            if !downloader.isDownloading {
                Text("\(downloader.finished.count) of \(downloader.downloads.count) downloaded").font(.headline)
            }
            FreeSpaceView(isFull: downloader.waitsForSpace)
            ScrollView {
                let failed = downloader.failed, failedIDs = Set(failed.map(\.id))
                VStack(spacing: 14) {
                    ForEach(failed + downloader.downloads.filter { !failedIDs.contains($0.id) }) { DownloadRow(download: $0) }
                }
            }
            .frame(maxHeight: 190)
            .scrollBounceBehavior(.basedOnSize)
            let finished = downloader.finished
            if downloader.isDownloading {
                Text("Keep the app open, preferably on a charger. Each file starts when the one before is done. If you leave, you get a notification when you are needed. Do not swipe the app away.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if !finished.isEmpty {
                Button("Open \(finished.count) ZIP files") {
                    downloader.forgetFinished()
                    dismiss()
                    Task { await library.add(finished) }
                }
                .buttonStyle(PrimaryButtonStyle())
            }
        }
        .padding(16)
        .background(.bar)
    }

}
