import SwiftUI
import UniformTypeIdentifiers

extension View {
    func filePicker(isPresented: Binding<Bool>, open: @escaping @MainActor ([URL]) async -> Void) -> some View {
        fileImporter(isPresented: isPresented, allowedContentTypes: [.zip], allowsMultipleSelection: true) { result in
            guard case .success(let urls) = result, !urls.isEmpty else { return }
            Task { await open(urls) }
        }
    }
}
