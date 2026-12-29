import Foundation

/// Parses memories_history.json.
enum MemoryHistory {
    private struct Root: Decodable {
        let rows: [Row]
        enum CodingKeys: String, CodingKey { case rows = "Saved Media" }
    }

    private struct Row: Decodable {
        let date: String
        let mediaType: String
        let location: String?
        enum CodingKeys: String, CodingKey {
            case date = "Date", mediaType = "Media Type", location = "Location"
        }
    }

    static func parse(_ data: Data) throws -> [HistoryRow] {
        let decoder = JSONDecoder()
        let rows = try (try? decoder.decode([Row].self, from: data)) ?? decoder.decode(Root.self, from: data).rows
        return rows.compactMap { row in
            guard let date = utcDate(row.date) else { return nil }
            return HistoryRow(
                date: date,
                kind: row.mediaType.lowercased() == "video" ? .video : .photo,
                place: row.location.flatMap(place)
            )
        }
    }

    /// Accepts "2024-03-15 18:22:07", with or without a trailing " UTC".
    static func utcDate(_ text: String) -> Date? {
        let iso = text.prefix(19).replacingOccurrences(of: " ", with: "T") + "Z"
        return try? Date(iso, strategy: .iso8601)
    }

    /// Accepts "Latitude, Longitude: 59.3, 18.0". Snapchat writes 0, 0 when the place is unknown.
    static func place(_ text: String) -> Place? {
        let numbers = (text.split(separator: ":").last ?? "")
            .split(separator: ",")
            .compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
        guard numbers.count == 2, numbers != [0, 0], abs(numbers[0]) <= 90, abs(numbers[1]) <= 180 else { return nil }
        return Place(latitude: numbers[0], longitude: numbers[1])
    }
}
