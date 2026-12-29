import UIKit
import WebKit

/// Finds the ZIPs on Snapchat's page and taps their download buttons, the same way the user would.
@Observable
@MainActor
final class PageFiles {
    /// Shared, so the page stays and the downloads go on when the view is closed.
    static let shared = PageFiles()

    private(set) var names: [String] = []
    var host = ""
    @ObservationIgnored private var isFetching = false
    @ObservationIgnored private lazy var navigation = PageNavigation(files: self)
    @ObservationIgnored private(set) lazy var view = navigation.makeView()
    @ObservationIgnored private let downloader = SnapchatDownloader.shared

    private init() {}

    /// Kept apart from the page's own scripts.
    private static let world = WKContentWorld.world(name: "PageFiles")

    /// Looks for a link to a ZIP, or for a button in a row that names exactly one ZIP.
    /// Rows with several buttons are only used when one of them clearly says download.
    private static let finder = """
        const fileName = /mydata~\\d+(?:-\\d+)?\\.zip/g;
        const labelOf = e => `${e.innerText || ''} ${e.getAttribute('aria-label') || ''} ${e.title || ''}`;
        const files = new Map();
        if (globalThis.isOutdated) return null;
        for (const element of document.querySelectorAll('a, button, [role="button"], [role="link"]')) {
            if (/delete|remove|cancel|radera|ta bort|avbryt/i.test(labelOf(element))) continue;
            let name = null;
            try { name = (new URL(element.href).pathname.match(/[^\\/]+\\.zip$/i) || [null])[0]; } catch {}
            for (let row = element, step = 0; !name && row && step < 6; row = row.parentElement, step++) {
                const names = new Set((row.innerText || '').match(fileName) || []);
                if (names.size === 1) name = [...names][0];
                if (names.size > 1) break;
            }
            if (name) files.set(decodeURIComponent(name), [...(files.get(decodeURIComponent(name)) || []), element]);
        }
        const button = name => {
            const all = files.get(name) || [];
            const downloads = all.filter(e => /download|ladda ner|hämta/i.test(labelOf(e)) || /\\.zip/i.test(e.href || ''));
            return downloads[0] || (all.length === 1 ? all[0] : null);
        };
        """

    /// Pages change without being loaded again, so this is asked every now and then.
    func watch() async {
        while !Task.isCancelled {
            await look()
            try? await Task.sleep(for: .seconds(2))
        }
    }

    private func look() async {
        names = await run("return [...files.keys()].filter(name => button(name));") as? [String] ?? []
    }

    /// Old links stop working, so the page is loaded again to get new ones.
    private func reload() async {
        _ = await run("globalThis.isOutdated = true;")
        view.reload()
        names = []
        for _ in 1...30 where names.isEmpty && downloader.nextQueued != nil {
            try? await Task.sleep(for: .seconds(1))
            await look()
        }
    }

    /// Downloads one at a time and gets a new link before each, since the links only work for a while.
    func download(_ names: [String]) async {
        downloader.enqueue(names)
        guard !isFetching else { return }
        isFetching = true
        defer { isFetching = false }
        while downloader.nextQueued != nil {
            await reload()
            // It may have been stopped during the reload.
            guard let next = downloader.nextQueued else { return }
            _ = await run("button(name)?.click();", ["name": next.name])
            for _ in 1...20 where downloader.nextQueued?.id == next.id { try? await Task.sleep(for: .milliseconds(400)) }
            if downloader.nextQueued?.id == next.id { await giveUp(next.id) }
            while let state = downloader.state(of: next.name), [.running, .waiting, .stopped].contains(state) {
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    /// The page may not work in the background, so then it is tried again when the app is opened.
    private func giveUp(_ id: UUID) async {
        guard UIApplication.shared.applicationState == .background else { return downloader.failToStart(id) }
        downloader.notify()
        while UIApplication.shared.applicationState == .background { try? await Task.sleep(for: .seconds(1)) }
    }

    /// Only the newest export, when there are several. The ZIP without a number is first, since it holds the dates and places.
    var newest: [String] {
        func number(_ name: String) -> Int { name.firstMatch(of: /~(\d+)/).flatMap { Int($0.1) } ?? 0 }
        func part(_ name: String) -> Int { name.firstMatch(of: /-(\d+)\.zip$/).flatMap { Int($0.1) } ?? 0 }
        let newest = names.map(number).max()
        return names.filter { number($0) == newest }.sorted { part($0) < part($1) }
    }

    private func run(_ script: String, _ arguments: [String: Any] = [:]) async -> Any? {
        try? await view.callAsyncJavaScript(Self.finder + script, arguments: arguments, contentWorld: Self.world)
    }
}
