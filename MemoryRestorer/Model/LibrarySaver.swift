import CoreLocation
import Photos
import SnapCore

/// Saves photos and videos to an album in Photos. The file name identifies a memory, so nothing is saved twice.
actor LibrarySaver {
    enum Failure: Error { case noAccess, noAlbum }

    static let albumName = "Snapchat Memories"
    /// Ends the file name of what was saved without its text.
    private static let noTextMark = "-no-text"
    private let albumName: String
    private var albumID: String?
    /// The files that are in the album now. Anything the user has deleted from Photos is not among them.
    private(set) var savedNames: Set<String>
    private var ownAssets: [String: String]
    /// Those that the album only has without their text.
    private let copiesWithoutText: [String: String]

    init(albumName: String = LibrarySaver.albumName) async throws {
        guard await PHPhotoLibrary.requestAuthorization(for: .readWrite) == .authorized else { throw Failure.noAccess }
        self.albumName = albumName
        var own: [String: String] = [:], withoutText: [String: String] = [:]
        // Reading a file name is slow, but it never changes. Only what the album has now is looked at.
        var fileNames = Stored<[String: [String]]>("albumFileNames", default: [:])
        var current: [String: [String]] = [:]
        if let album = Self.findAlbum(named: albumName) {
            albumID = album.localIdentifier
            PHAsset.fetchAssets(in: album, options: nil).enumerateObjects { asset, _, _ in
                let id = asset.localIdentifier
                let names = fileNames.value[id] ?? PHAssetResource.assetResources(for: asset).map(\.originalFilename)
                current[id] = names
                for name in names {
                    let fullName = name.replacing(Self.noTextMark, with: "")
                    if name == fullName { own[name] = id } else { withoutText[fullName] = id }
                }
            }
            if albumName == Self.albumName, current != fileNames.value { fileNames.value = current }
        }
        copiesWithoutText = withoutText.filter { own[$0.key] == nil }
        own.merge(copiesWithoutText) { own, _ in own }
        ownAssets = own
        savedNames = Set(own.keys)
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

    /// Everything except what the album already has for these memories, or for others whose ZIPs are gone.
    /// What the user has put there is included.
    func otherAssets(than memories: [Memory]) -> [PHAsset] {
        let ids = Set(memories.flatMap(\.clips).map(\.id))
        let own = Set(ownAssets.filter { name, _ in
            let id = (name as NSString).deletingPathExtension.replacing("-joined", with: "")
            return ids.contains(id) || id.wholeMatch(of: /\d{4}-\d{2}-\d{2}_[0-9A-Fa-f-]{36}/) != nil
        }.values)
        return Self.allAssets().filter { !own.contains($0.localIdentifier) }
    }

    static func exists(_ assetID: String) -> Bool {
        PHAsset.fetchAssets(withLocalIdentifiers: [assetID], options: nil).count > 0
    }

    /// iOS asks the user first, and the photos can be restored from Recently Deleted.
    static func delete(_ assetIDs: [String]) async throws {
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.deleteAssets(PHAsset.fetchAssets(withLocalIdentifiers: assetIDs, options: nil))
        }
    }

    #if DEBUG
    /// Lets tests delete as the user would in Photos.
    static func emptyAlbum() async throws {
        guard let album = findAlbum(named: albumName) else { return }
        var ids: [String] = []
        PHAsset.fetchAssets(in: album, options: nil).enumerateObjects { asset, _, _ in ids.append(asset.localIdentifier) }
        try await delete(ids)
    }
    #endif

    func contains(_ name: String) -> Bool {
        savedNames.contains(name)
    }

    /// The copy in the album when it lacks the text of the memory.
    func copyWithoutText(of memory: Memory) -> String? {
        memory.hasOverlay ? copiesWithoutText[memory.fileName] : nil
    }

    /// The place may have been filled in after the album got its copy.
    func hasNoLess(_ memory: Memory, than copyID: String) -> Bool {
        func asset(_ id: String) -> PHAsset? { PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject }
        guard let own = ownAssets[memory.fileName].flatMap(asset), let copy = asset(copyID) else { return false }
        return (own.location != nil || copy.location == nil) && Double(copy.pixelWidth) <= Double(own.pixelWidth) * 1.1
    }

    func save(_ memory: Memory, withText: Bool = true, from export: SnapExport) async throws {
        let isMarked = !withText && memory.hasOverlay
        let name = isMarked ? memory.fileName.replacing(".", with: "\(Self.noTextMark).") : memory.fileName
        let memory = withText ? memory : memory.withoutText
        defer { if savedNames.contains(name) { savedNames.insert(memory.fileName) } }
        switch memory.kind {
        case .photo:
            let photo = try await export.finishedPhoto(memory)
            try await save(photo, name: name, date: memory.date, place: memory.place)
        case .video:
            try await export.withFinishedVideo(memory) { file in
                try await add(name: name, date: memory.date, place: memory.place) { request, options in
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
