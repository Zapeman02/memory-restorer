import SwiftUI

/// Lets the user log in on Snapchat's own page and download the ZIPs straight into the app.
struct DownloadView: View {
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var host = ""
    @State private var visit = 0
    @State private var files = PageFiles()
    @State private var asksToStop = false

    private let downloader = SnapchatDownloader.shared

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if downloader.downloads.isEmpty { hint }
                SnapchatBrowser(start: Self.start, host: $host, files: files).id(visit)
                if !missing.isEmpty, !downloader.waitsForSpace || downloader.finished.isEmpty { downloadAll }
                if !downloader.downloads.isEmpty { downloads }
            }
            .navigationTitle(host)
            .navigationBarTitleDisplayMode(.inline)
            .task { await files.watch() }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
                ToolbarItem {
                    Menu("More", systemImage: "ellipsis") {
                        Button("Reload", systemImage: "arrow.clockwise") { visit += 1 }
                        Button("Log out from Snapchat", systemImage: "rectangle.portrait.and.arrow.right", action: logOut)
                    }
                }
            }
        }
    }

    private var downloadAll: some View {
        let hasFailed = !downloader.failed.isEmpty
        let title: LocalizedStringKey = if files.isTapping { "Starting the downloads" }
            else if downloader.waitsForSpace { "Download the next \(missing.count)" }
            else if hasFailed { "Download \(missing.count) again" }
            else { "Download all \(missing.count)" }
        return Button(title) {
            Task { await files.tapAll(except: here, reloads: hasFailed) { here.contains($0) } }
        }
        .buttonStyle(PrimaryButtonStyle())
        .disabled(files.isTapping)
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
                            files.stopTapping()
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
                Text("You can lock the phone and get a notification when it is done. Do not swipe the app away, since that stops the download.")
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

    private func logOut() {
        Task {
            await SnapchatBrowser.logOut()
            visit += 1
        }
    }

    private static var start: URL {
        #if DEBUG
        if let text = UserDefaults.standard.string(forKey: "snapchat"), let url = URL(string: text) { return url }
        #endif
        return URL(string: "https://accounts.snapchat.com")!
    }
}
