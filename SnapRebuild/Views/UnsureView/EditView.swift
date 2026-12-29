import MapKit
import SnapCore
import SwiftUI

struct EditView: View {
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
