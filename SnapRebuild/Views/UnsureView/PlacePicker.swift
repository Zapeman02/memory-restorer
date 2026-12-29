import MapKit
import SnapCore
import SwiftUI

struct PlacePicker: View {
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
