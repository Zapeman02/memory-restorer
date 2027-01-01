import Foundation

enum FreeSpace {
    /// Exports are often this large or larger, so with less there is a risk that it will not fit.
    private static let low: Int64 = 10_000_000_000

    static var isLow: Bool { bytes.map { $0 < low } ?? false }

    /// What iOS can free up for something the user has asked for. Nil when it is unknown.
    static var bytes: Int64? {
        #if DEBUG
        let pretended = Int64(UserDefaults.standard.integer(forKey: "freeSpace"))
        if pretended > 0 { return pretended }
        #endif
        let values = try? URL.documentsDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage.flatMap { $0 > 0 ? $0 : nil }
    }
}
