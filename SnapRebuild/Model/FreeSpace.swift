import Foundation

enum FreeSpace {
    /// Snapchat splits exports into ZIPs of at most 2 GB.
    private static let maxZipSize: Int64 = 2 << 30

    /// Exports are often this large or larger, so with less there is a risk that it will not fit.
    private static let low: Int64 = 10_000_000_000

    static var isLow: Bool { bytes.map { $0 < low } ?? false }

    /// What iOS can free up for something the user has asked for. Nil when it is unknown.
    static var bytes: Int64? {
        #if DEBUG
        let pretended = Int64(UserDefaults.standard.integer(forKey: "freeSpace"))
        if pretended > 0 { return pretended }
        #endif
        let values = try? URL.applicationSupportDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage.flatMap { $0 > 0 ? $0 : nil }
    }

    /// The most that may be needed, since the memories are in both the ZIPs and Photos until the ZIPs are deleted.
    static func needed(forZips count: Int) -> Int64 { Int64(count) * maxZipSize * 2 }
}
