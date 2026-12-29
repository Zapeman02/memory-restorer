import CoreLocation
import Photos
import SnapCore

/// Saves photos and videos to an album in Photos. The file name identifies a memory, so nothing is saved twice.
actor LibrarySaver {
    enum Failure: Error { case noAccess, noAlbum }

    static let albumName = "Snapchat Memories"
    private let albumName: String
    private var albumID: String?
    private(set) var savedNames: Set<String>

    init(albumName: String = LibrarySaver.albumName) async throws {
        guard await PHPhotoLibrary.requestAuthorization(for: .readWrite) == .authorized else { throw Failure.noAccess }
        self.albumName = albumName
        var names: Set<String> = []
        if let album = Self.findAlbum(named: albumName) {
            albumID = album.localIdentifier
            PHAsset.fetchAssets(in: album, options: nil).enumerateObjects { asset, _, _ in
                names.formUnion(PHAssetResource.assetResources(for: asset).map(\.originalFilename))
            }
        }
        savedNames = names
    }

    private func findOrCreateAlbum() async throws -> String {
        if let albumID { return albumID }
        let albumName = albumName
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: albumName)
        }
        guard let album = Self.findAlbum(named: albumName) else { throw Failure.noAlbum }
        albumID = album.localIdentifier
        return album.localIdentifier
    }

    /// Everything in Photos that is not hidden.
    static func allAssets() -> [PHAsset] {
        var assets: [PHAsset] = []
        PHAsset.fetchAssets(with: nil).enumerateObjects { asset, _, _ in assets.append(asset) }
        return assets
    }

    /// Photos and videos outside our own album.
    func otherAssets() -> [PHAsset] {
        var own: Set<String> = []
        if let albumID, let album = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [albumID], options: nil).firstObject {
            PHAsset.fetchAssets(in: album, options: nil).enumerateObjects { asset, _, _ in own.insert(asset.localIdentifier) }
        }
        return Self.allAssets().filter { !own.contains($0.localIdentifier) }
    }

    /// iOS asks the user first, and the photos can be restored from Recently Deleted.
    static func delete(_ assetIDs: [String]) async throws {
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.deleteAssets(PHAsset.fetchAssets(withLocalIdentifiers: assetIDs, options: nil))
        }
    }

    func contains(_ name: String) -> Bool {
        savedNames.contains(name)
    }

    func save(_ memory: Memory, from export: SnapExport) async throws {
        switch memory.kind {
        case .photo:
            let photo = try await export.finishedPhoto(memory)
            try await save(photo, name: memory.fileName, date: memory.date, place: memory.place)
        case .video:
            try await export.withFinishedVideo(memory) { file in
                try await add(name: memory.fileName, date: memory.date, place: memory.place) { request, options in
                    options.shouldMoveFile = true
                    request.addResource(with: .video, fileURL: file, options: options)
                }
            }
        }
    }

    func save(_ photo: Data, name: String, date: Date, place: Place?) async throws {
        try await add(name: name, date: date, place: place) { request, options in
            request.addResource(with: .photo, data: photo, options: options)
        }
    }

    private func add(name: String, date: Date, place: Place?,
                     resource: @escaping @Sendable (PHAssetCreationRequest, PHAssetResourceCreationOptions) -> Void) async throws {
        let albumID = try await findOrCreateAlbum()
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            let options = PHAssetResourceCreationOptions()
            options.originalFilename = name
            resource(request, options)
            request.creationDate = date
            request.location = place.map { CLLocation(latitude: $0.latitude, longitude: $0.longitude) }
            let album = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [albumID], options: nil).firstObject
            if let album, let asset = request.placeholderForCreatedAsset {
                PHAssetCollectionChangeRequest(for: album)?.addAssets([asset] as NSArray)
            }
        }
        savedNames.insert(name)
    }

    static func findAlbum(named name: String) -> PHAssetCollection? {
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "title = %@", name)
        return PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: options).firstObject
    }
}
