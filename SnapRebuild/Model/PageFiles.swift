import WebKit

/// Finds the ZIPs on Snapchat's page and taps their download buttons, the same way the user would.
@Observable
@MainActor
final class PageFiles {
    private(set) var names: [String] = []
    private(set) var isTapping = false
    private var isStopped = false
    weak var view: WKWebView?

    /// Kept apart from the page's own scripts.
    private static let world = WKContentWorld.world(name: "PageFiles")

    /// Looks for a link to a ZIP, or for a button in a row that names exactly one ZIP.
    /// Rows with several buttons are only used when one of them clearly says download.
    private static let finder = """
        const fileName = /mydata~\\d+(?:-\\d+)?\\.zip/g;
        const labelOf = e => `${e.innerText || ''} ${e.getAttribute('aria-label') || ''} ${e.title || ''}`;
        const files = new Map();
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
            if !isTapping { await look() }
            try? await Task.sleep(for: .seconds(2))
        }
    }

    private func look() async {
        names = await run("return [...files.keys()].filter(name => button(name));") as? [String] ?? []
    }

    /// Old links stop working, so the page is loaded again to get new ones.
    private func reload() async {
        view?.reload()
        names = []
        for _ in 1...30 where names.isEmpty && !isStopped {
            try? await Task.sleep(for: .seconds(1))
            await look()
        }
    }

    /// `isStarted` tells when a tap has led to a download.
    func tapAll(except skipped: Set<String>, reloads: Bool, isStarted: (String) -> Bool) async {
        isTapping = true
        isStopped = false
        defer { isTapping = false }
        if reloads { await reload() }
        for name in newest where !skipped.contains(name) && !isStopped {
            _ = await run("button(name)?.click();", ["name": name])
            for _ in 1...20 where !isStarted(name) { try? await Task.sleep(for: .milliseconds(400)) }
        }
    }

    func stopTapping() { isStopped = true }

    /// Only the newest export, when there are several. The ZIP without a number is first, since it holds the dates and places.
    var newest: [String] {
        func number(_ name: String) -> Int { name.firstMatch(of: /~(\d+)/).flatMap { Int($0.1) } ?? 0 }
        func part(_ name: String) -> Int { name.firstMatch(of: /-(\d+)\.zip$/).flatMap { Int($0.1) } ?? 0 }
        let newest = names.map(number).max()
        return names.filter { number($0) == newest }.sorted { part($0) < part($1) }
    }

    private func run(_ script: String, _ arguments: [String: Any] = [:]) async -> Any? {
        guard let view else { return nil }
        return try? await view.callAsyncJavaScript(Self.finder + script, arguments: arguments, contentWorld: Self.world)
    }
}
