import Foundation
import Testing
@testable import MemoryRestorer

@Test func showsWhatWasHiddenWithoutReplacingAnything() throws {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let hidden = root.appending(path: "hidden"), visible = root.appending(path: "visible")
    func write(_ text: String, to file: URL) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file)
    }
    func text(_ path: String) -> String? { try? String(contentsOf: visible.appending(path: path), encoding: .utf8) }

    try write("zip", to: hidden.appending(path: "Imports/a.zip"))
    try write("video", to: hidden.appending(path: "Videos/b.mp4"))
    try write("overlay", to: hidden.appending(path: "Videos/b-overlay"))
    try write("swiped", to: hidden.appending(path: "photoDecisions.json"))
    try write("old", to: hidden.appending(path: "decisions.json"))
    try write("new", to: visible.appending(path: "Progress/decisions.json"))

    AppFolder.showHidden(from: hidden, in: visible)

    #expect(text("ZIP files/a.zip") == "zip")
    #expect(text("Videos/b.mp4") == "video")
    #expect(text("Videos/b-overlay") == "overlay")
    #expect(text("Progress/photoDecisions.json") == "swiped")
    #expect(text("Progress/decisions.json") == "new")
    #expect(!FileManager.default.fileExists(atPath: hidden.appending(path: "Imports/a.zip").path))
}
