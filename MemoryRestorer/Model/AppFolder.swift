import Foundation

/// Folders that are shown in Files, so everything can be moved to another copy of the app.
enum AppFolder {
    static let zips = visible.appending(path: "ZIP files")
    static let videos = visible.appending(path: "Videos")
    static let progress = visible.appending(path: "Progress")

    private static let visible = {
        showHidden(from: .applicationSupportDirectory, in: .documentsDirectory)
        return URL.documentsDirectory
    }()

    /// Moves what earlier versions kept hidden. What is already in the visible place is never replaced.
    static func showHidden(from hidden: URL, in visible: URL) {
        move("zip", from: hidden.appending(path: "Imports"), to: visible.appending(path: "ZIP files"))
        move(nil, from: hidden.appending(path: "Videos"), to: visible.appending(path: "Videos"))
        move("json", from: hidden, to: visible.appending(path: "Progress"))
    }

    private static func move(_ type: String?, from old: URL, to new: URL) {
        let all = (try? FileManager.default.contentsOfDirectory(at: old, includingPropertiesForKeys: nil)) ?? []
        let files = all.filter { type == nil || $0.pathExtension == type }
        guard !files.isEmpty else { return }
        try? FileManager.default.createDirectory(at: new, withIntermediateDirectories: true)
        for file in files { try? FileManager.default.moveItem(at: file, to: new.appending(path: file.lastPathComponent)) }
    }
}
