import SwiftUI
import WebKit

/// Shows Snapchat's own page. The app never reads what is typed there. ZIP files are handed to the downloader.
struct SnapchatBrowser: UIViewRepresentable {
    static func logOut() async {
        await WKWebsiteDataStore.default().removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
        goToStart()
    }

    static func goToStart() { PageFiles.shared.view.load(URLRequest(url: start)) }

    private static var start: URL {
        #if DEBUG
        if let text = UserDefaults.standard.string(forKey: "snapchat"), let url = URL(string: text) { return url }
        #endif
        return URL(string: "https://accounts.snapchat.com")!
    }

    func makeUIView(context: Context) -> WKWebView {
        let view = PageFiles.shared.view
        if view.url == nil { Self.goToStart() }
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {}
}
