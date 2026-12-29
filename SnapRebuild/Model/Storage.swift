import Foundation
import SnapCore

/// A value kept between launches as a JSON file.
struct Stored<Value: Codable> {
    private let file: URL
    var value: Value {
        didSet {
            try? FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
            try? JSONEncoder().encode(value).write(to: file, options: .atomic)
        }
    }

    init(_ name: String, default defaultValue: Value) {
        file = .applicationSupportDirectory.appending(path: "\(name).json")
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "resetStorage") { try? FileManager.default.removeItem(at: file) }
        #endif
        value = (try? JSONDecoder().decode(Value.self, from: Data(contentsOf: file))) ?? defaultValue
    }
}

/// A date and place the user has filled in.
struct Edit: Codable {
    let date: Date
    let place: Place?
}

/// Remembers the chosen ZIPs so an import can continue after a restart.
enum ExportBookmarks {
    private static let key = "exportBookmarks"

    static func save(_ urls: [URL]) {
        UserDefaults.standard.set(urls.filter { !ZipStore.contains($0) }.compactMap { try? $0.bookmarkData() }, forKey: key)
    }

    static func load() -> [URL] {
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "resetStorage") { save([]) }
        #endif
        let bookmarks = UserDefaults.standard.array(forKey: key) as? [Data] ?? []
        return bookmarks.compactMap { data in
            var isStale = false
            return try? URL(resolvingBookmarkData: data, bookmarkDataIsStale: &isStale)
        }
    }
}
