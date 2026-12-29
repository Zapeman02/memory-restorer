import MapKit
import SnapCore
import SwiftUI

struct UnsureView: View {
    @Environment(Library.self) private var library
    @State private var edited: Memory?
    @State private var kind = MediaKind.photo

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Show", selection: $kind) {
                    Text("Photos (\(count(.photo)))").tag(MediaKind.photo)
                    Text("Videos (\(count(.video)))").tag(MediaKind.video)
                }
                .pickerStyle(.segmented)
                .padding(16)
                list
            }
            .navigationTitle("Unsure")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(item: $edited) { memory in
                if memory.issues.contains(.clipOrderUnclear) {
                    ClipOrderView(memory: memory, pieces: library.pieces(of: memory))
                } else {
                    EditView(memory: memory)
                }
            }
        }
    }

    private func count(_ kind: MediaKind) -> Int {
        library.unsure.count { $0.kind == kind }
    }

    private var list: some View {
        List(library.unsure.filter { $0.kind == kind }) { memory in
            Button { edited = memory } label: {
                HStack(spacing: 16) {
                    Thumbnail(memory: memory)
                        .frame(width: 66, height: 88)
                        .clipShape(.rect(cornerRadius: 10))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(memory.date, format: .dateTime.day().month(.wide).year()).font(.headline)
                        ForEach(memory.issues, id: \.self) { issue in
                            Text(issue.explanation).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.tertiary)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("unsure")
        }
        .listStyle(.plain)
        .overlay {
            if count(kind) == 0 {
                ContentUnavailableView("Nothing to check", systemImage: "checkmark.circle",
                                       description: Text("Everything here has a date and is in the album."))
            }
        }
    }
}

private extension Issue {
    var explanation: LocalizedStringKey {
        switch self {
        case .noHistoryRow: "Only the day is known"
        case .placeUnclear: "The place is unclear"
        case .overlayUnreadable: "Its text or drawing is missing"
        case .clipOrderUnclear: "The order of the clips is unclear"
        }
    }

    var question: LocalizedStringKey {
        switch self {
        case .noHistoryRow: "Snapchat did not include the time and place, only the day. Fill them in if you know them."
        case .placeUnclear: "Several memories have the same time but different places. Choose the right one if you know it."
        case .overlayUnreadable: "The text or drawing you added in Snapchat could not be opened. The rest is complete."
        case .clipOrderUnclear: "The order of the clips is unclear"
        }
    }
}

private struct EditView: View {
    let memory: Memory
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var date: Date
    @State private var place: Place?

    init(memory: Memory) {
        self.memory = memory
        _date = State(initialValue: memory.date)
        _place = State(initialValue: memory.place)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(memory.issues, id: \.self) { issue in
                        Label { Text(issue.question) } icon: { Image(systemName: "questionmark.circle.fill").foregroundStyle(.orange) }
                    }
                    Thumbnail(memory: memory)
                        .aspectRatio(9 / 16, contentMode: .fit)
                        .clipShape(.rect(cornerRadius: 16))
                        .frame(maxWidth: .infinity, maxHeight: 380)
                        .listRowBackground(Color.clear)
                }
                Section {
                    DatePicker("Date", selection: $date, in: ...Date.now)
                }
                Section {
                    PlacePicker(place: $place, suggestions: suggestions)
                        .frame(height: 280)
                        .listRowInsets(EdgeInsets())
                    if place != nil { Button("Remove place", role: .destructive) { place = nil } }
                } header: {
                    Text(place == nil ? "No place chosen" : "Place")
                } footer: {
                    Text(suggestions.isEmpty
                         ? "Tap the map to choose a place, or leave it empty."
                         : "Tap one of the suggestions or anywhere on the map, or leave it empty.")
                }
            }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 10) {
                    Button("Looks good, add to the album") {
                        library.resolve(memory, date: date, place: place)
                        dismiss()
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    Button("Remove", role: .destructive) {
                        library.remove([memory.id])
                        dismiss()
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    .foregroundStyle(.red)
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 12)
                .background(.bar)
            }
            .navigationTitle(Text(memory.kind == .video ? "Does the video look good?" : "Does the photo look good?"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }

    private var suggestions: [Place] {
        for case .placeUnclear(let places) in memory.issues { return places }
        return []
    }
}

private struct PlacePicker: View {
    @Binding var place: Place?
    let suggestions: [Place]

    var body: some View {
        MapReader { proxy in
            Map {
                ForEach(suggestions, id: \.self) { suggestion in
                    Annotation("Suggestion", coordinate: suggestion.coordinate) {
                        Button { place = suggestion } label: {
                            Image(systemName: "questionmark.circle.fill")
                                .font(.title)
                                .foregroundStyle(.black, Color.brand)
                        }
                    }
                }
                if let place { Marker("Chosen place", coordinate: place.coordinate) }
            }
            .onTapGesture { point in
                guard let coordinate = proxy.convert(point, from: .local) else { return }
                place = Place(latitude: coordinate.latitude, longitude: coordinate.longitude)
            }
        }
    }
}

private extension Place {
    var coordinate: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }
}
