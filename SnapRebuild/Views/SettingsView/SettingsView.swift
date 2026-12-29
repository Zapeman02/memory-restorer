import SnapCore
import SwiftUI

struct SettingsView: View {
    @Environment(Library.self) private var library
    @Environment(\.openURL) private var openURL
    @State private var showsDownload = false
    @State private var showsImports = false
    @State private var showsGuide = false
    @State private var asksToLogOut = false

    var body: some View {
        NavigationStack {
            List {
                Section("Snapchat") {
                    row("Download from Snapchat", "arrow.down.circle") { showsDownload = true }
                    row("Imported ZIP files", library.lacksZips ? "exclamationmark.triangle" : "doc.zipper") { showsImports = true }
                    row("How to get your files", "questionmark.circle") { showsGuide = true }
                    row("Log out from Snapchat", "rectangle.portrait.and.arrow.right") { asksToLogOut = true }
                }
                Section("In the app") {
                    LabeledContent("Photos", value: count(.photo), format: .number)
                    LabeledContent("Videos", value: count(.video), format: .number)
                    LabeledContent("ZIP files in the app", value: zipSize, format: .byteCount(style: .file))
                    if let free = FreeSpace.bytes { LabeledContent("Free on this iPhone", value: free, format: .byteCount(style: .file)) }
                    TotalRemoved()
                }
                Section {
                    row("See what takes up space", "chart.bar.fill", action: openStorage)
                } footer: {
                    Text("If only Settings opens, go to General and iPhone Storage.")
                }
                Section {
                    row("Language, notifications and Photos access", "gearshape") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                    if let version { LabeledContent("Version", value: version) }
                } footer: {
                    Text("Your photos never leave this phone. This app is not made by Snapchat.")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .fullScreenCover(isPresented: $showsDownload) { DownloadView() }
            .sheet(isPresented: $showsImports) { ImportsView() }
            .sheet(isPresented: $showsGuide) { GuideView() }
            .alert("Log out from Snapchat?", isPresented: $asksToLogOut) {
                Button("Log out", role: .destructive) { Task { await SnapchatBrowser.logOut() } }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Your memories stay in the app. You log in again the next time you download.")
            }
        }
    }

    /// Apple has no public link to the page, so it may stop at the start of Settings.
    private func openStorage() {
        guard let page = URL(string: "App-prefs:General&path=STORAGE_MGMT"), let settings = URL(string: UIApplication.openSettingsURLString) else { return }
        openURL(page) { isOpened in if !isOpened { openURL(settings) } }
    }

    private func row(_ title: LocalizedStringKey, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Label(title, systemImage: symbol).foregroundStyle(.primary) }
    }

    private func count(_ kind: MediaKind) -> Int {
        (library.album + library.unsure).count { $0.kind == kind }
    }

    private var zipSize: Int64 {
        library.imports.filter(\.isInApp).reduce(0) { $0 + $1.size }
    }

    private var version: String? {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
    }
}
