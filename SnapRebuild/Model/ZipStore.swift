import Foundation
import SnapCore

/// ZIPs that were moved from Files into the app.
enum ZipStore {
    private static let folder = URL.applicationSupportDirectory.appending(path: "Imports")

    enum Failure: Error { case damagedCopy, originalNotDeleted }

    static func all() -> [URL] {
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "resetStorage") { try? FileManager.default.removeItem(at: folder) }
        #endif
        let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        return (files ?? []).filter { $0.pathExtension == "zip" }
    }

    static func contains(_ zip: URL) -> Bool {
        zip.deletingLastPathComponent().resolvingSymlinksInPath().path == folder.resolvingSymlinksInPath().path
    }

    /// The original is only deleted once the copy is known to be whole. On the same disk a copy takes no extra space.
    static func move(_ zip: URL) async throws -> URL {
        try createFolder()
        let file = folder.appending(path: zip.lastPathComponent)
        let copy = folder.appending(path: "\(UUID()).unfinished")
        do {
            var failure: NSError?
            var copying: Result<Void, Error> = .success(())
            NSFileCoordinator().coordinate(readingItemAt: zip, error: &failure) { original in
                copying = Result { try FileManager.default.copyItem(at: original, to: copy) }
            }
            if let failure { throw failure }
            try copying.get()
            guard try size(of: copy) == size(of: zip), SnapExport.isReadable(copy) else { throw Failure.damagedCopy }
            try FileManager.default.moveItem(at: copy, to: file)
        } catch {
            try? FileManager.default.removeItem(at: copy)
            throw error
        }
        guard await delete(zip) else {
            try? FileManager.default.removeItem(at: file)
            throw Failure.originalNotDeleted
        }
        return file
    }

    /// Takes over a finished download. A whole ZIP that is already here may be open, so it is kept.
    static func receive(_ download: URL, name: String) throws -> URL {
        try createFolder()
        let file = folder.appending(path: URL(filePath: name).lastPathComponent)
        if SnapExport.isReadable(file) { return file }
        try? FileManager.default.removeItem(at: file)
        try FileManager.default.moveItem(at: download, to: file)
        return file
    }

    static func delete(_ zip: URL) async -> Bool {
        NSFileCoordinator().coordinate(writingItemAt: zip, options: .forDeleting, error: nil) { file in
            try? FileManager.default.removeItem(at: file)
        }
        return !FileManager.default.fileExists(atPath: zip.path)
    }

    /// Many gigabytes would otherwise fill the user's iCloud backup.
    private static func createFolder() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var folder = folder
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
    }

    private static func size(of file: URL) throws -> Int {
        try FileManager.default.attributesOfItem(atPath: file.path)[.size] as? Int ?? 0
    }
}
