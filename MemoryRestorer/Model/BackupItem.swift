import Photos
import SnapCore

/// A Snapchat memory, or anything else in Photos, that goes into a backup.
enum BackupItem {
    case memory(Memory)
    case asset(PHAsset)

    private enum Failure: Error { case noFile }

    var date: Date {
        switch self {
        case .memory(let memory): memory.date
        case .asset(let asset): asset.creationDate ?? asset.modificationDate ?? .now
        }
    }

    var isVideo: Bool {
        switch self {
        case .memory(let memory): memory.kind == .video
        case .asset(let asset): asset.mediaType == .video
        }
    }

    /// Photos does not tell the size of a file, so for an asset this is a guess from its resolution.
    var estimatedSize: Int64 {
        switch self {
        case .memory(let memory):
            return memory.size
        case .asset(let asset):
            let pixels = Double(asset.pixelWidth * asset.pixelHeight)
            return Int64(asset.mediaType == .video ? pixels * asset.duration * 0.5 : pixels * 0.25)
        }
    }

    var baseName: String {
        switch self {
        case .memory(let memory):
            return (memory.fileName as NSString).deletingPathExtension
        case .asset(let asset):
            let resources = PHAssetResource.assetResources(for: asset)
            let original = resources.first { $0.type == .photo || $0.type == .video } ?? resources.first
            return ((original?.originalFilename ?? "Photo") as NSString).deletingPathExtension
        }
    }

    func write(to folder: URL, from export: SnapExport) async throws -> [URL] {
        switch self {
        case .memory(let memory):
            let file = folder.appending(path: memory.fileName)
            switch memory.kind {
            case .photo: try await export.finishedPhoto(memory).write(to: file)
            case .video: try await export.writeFinishedVideo(memory, to: file)
            }
            return [file]
        case .asset(let asset):
            return try await Self.write(asset, to: folder)
        }
    }

    /// Copies the files as they are, in the edited version if there is one, with the video of a Live Photo.
    private static func write(_ asset: PHAsset, to folder: URL) async throws -> [URL] {
        let resources = PHAssetResource.assetResources(for: asset)
        let wanted: [[PHAssetResourceType]] = asset.mediaType == .video
            ? [[.fullSizeVideo, .video]]
            : [[.fullSizePhoto, .photo], [.fullSizePairedVideo, .pairedVideo]]
        let chosen = wanted.compactMap { types in
            types.lazy.compactMap { type in resources.first { $0.type == type } }.first
        }
        guard !chosen.isEmpty else { throw Failure.noFile }
        let options = PHAssetResourceRequestOptions()
        options.isNetworkAccessAllowed = true
        var files: [URL] = []
        for (index, resource) in chosen.enumerated() {
            let fileExtension = (resource.originalFilename as NSString).pathExtension
            let file = folder.appending(path: "\(index).\(fileExtension)")
            try await PHAssetResourceManager.default().writeData(for: resource, toFile: file, options: options)
            files.append(file)
        }
        return files
    }
}
