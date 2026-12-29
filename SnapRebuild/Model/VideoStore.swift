import Foundation
import SnapCore

struct VideoItem: Identifiable, Codable {
    let id: String
    let date: Date
    let place: Place?
    let issues: [Issue]?

    init(_ memory: Memory) {
        id = memory.id
        date = memory.date
        place = memory.place
        issues = memory.issues
    }
}

/// Videos that are kept in the app because their ZIP was deleted before they were saved.
enum VideoStore {
    private static let folder = URL.applicationSupportDirectory.appending(path: "Videos")

    static func memory(_ item: VideoItem) -> Memory? {
        guard FileManager.default.fileExists(atPath: file(item.id).path) else { return nil }
        let overlay = overlayFile(item.id)
        return Memory(storedVideo: item.id, file: file(item.id),
                      overlay: FileManager.default.fileExists(atPath: overlay.path) ? overlay : nil,
                      date: item.date, place: item.place, issues: item.issues ?? [])
    }

    static func moveOverlaysIntoApp(_ videos: [Memory], from export: SnapExport) async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for video in videos {
            guard let overlay = video.overlay else { continue }
            try await export.data(for: overlay).write(to: overlayFile(video.id), options: .atomic)
        }
    }

    static func moveIntoApp(_ video: Memory, from export: SnapExport) async throws {
        let file = file(video.id)
        try? FileManager.default.removeItem(at: file)
        do {
            try await export.extract(video.main, to: file)
        } catch {
            try? FileManager.default.removeItem(at: file)
            throw error
        }
    }

    static func delete(_ id: String) {
        try? FileManager.default.removeItem(at: file(id))
        try? FileManager.default.removeItem(at: overlayFile(id))
    }

    private static func file(_ id: String) -> URL { folder.appending(path: "\(id).mp4") }
    private static func overlayFile(_ id: String) -> URL { folder.appending(path: "\(id)-overlay") }
}
