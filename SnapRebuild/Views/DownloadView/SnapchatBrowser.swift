import SwiftUI
import WebKit

/// Shows Snapchat's own page. The app never reads what is typed there. ZIP files are handed to the downloader.
struct SnapchatBrowser: UIViewRepresentable {
    let start: URL
    @Binding var host: String
    let files: PageFiles

    static func logOut() async {
        await WKWebsiteDataStore.default().removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
    }

    func makeCoordinator() -> Coordinator { Coordinator(host: $host) }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = true
        let view = WKWebView(frame: .zero, configuration: configuration)
        files.view = view
        view.navigationDelegate = context.coordinator
        view.uiDelegate = context.coordinator
        view.allowsBackForwardNavigationGestures = true
        view.load(URLRequest(url: start))
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {}

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        private let host: Binding<String>

        init(host: Binding<String>) { self.host = host }

        func webView(_ view: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            let url = action.request.url
            guard action.shouldPerformDownload || url?.pathExtension.lowercased() == "zip" else { return .allow }
            guard let url, url.scheme == "https" || url.scheme == "http" else { return .cancel }
            await download(action.request, name: url.lastPathComponent, from: view)
            return .cancel
        }

        func webView(_ view: WKWebView, decidePolicyFor response: WKNavigationResponse) async -> WKNavigationResponsePolicy {
            guard let http = response.response as? HTTPURLResponse, let url = http.url else { return .allow }
            let isFile = http.value(forHTTPHeaderField: "Content-Disposition")?.lowercased().hasPrefix("attachment") == true
            guard isFile || !response.canShowMIMEType, http.statusCode < 400 else { return .allow }
            await download(URLRequest(url: url), name: http.suggestedFilename ?? url.lastPathComponent, from: view)
            return .cancel
        }

        /// Links that would open a new tab are opened here instead.
        func webView(_ view: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction,
                     windowFeatures: WKWindowFeatures) -> WKWebView? {
            view.load(action.request)
            return nil
        }

        func webView(_ view: WKWebView, didCommit navigation: WKNavigation!) { host.wrappedValue = view.url?.host() ?? "" }


        /// The download has the same cookies as the page, but only those meant for the address it goes to.
        private func download(_ request: URLRequest, name: String, from view: WKWebView) async {
            guard let url = request.url, let host = url.host() else { return }
            let cookies = await view.configuration.websiteDataStore.httpCookieStore.allCookies().filter { cookie in
                let domain = cookie.domain.trimmingPrefix(".")
                let matchesHost = cookie.domain.hasPrefix(".") ? host == domain || host.hasSuffix(".\(domain)") : host == domain
                return matchesHost && url.path().hasPrefix(cookie.path) && (!cookie.isSecure || url.scheme == "https")
            }
            var request = request
            for (field, value) in HTTPCookie.requestHeaderFields(with: cookies) { request.setValue(value, forHTTPHeaderField: field) }
            SnapchatDownloader.shared.start(request, name: name)
        }
    }
}
