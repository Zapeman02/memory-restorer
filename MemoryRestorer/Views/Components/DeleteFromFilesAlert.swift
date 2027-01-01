import SwiftUI

extension View {
    func asksToDeleteFromFiles(isPresented: Binding<Bool>) -> some View {
        modifier(DeleteFromFilesAlert(isPresented: isPresented))
    }
}

struct DeleteFromFilesAlert: ViewModifier {
    @Binding var isPresented: Bool

    @Environment(Library.self) private var library

    func body(content: Content) -> some View {
        content
            .alert("Move into the app and delete from Files?", isPresented: $isPresented) {
                Button("Yes, delete from Files") { Task { await library.moveZipsIntoApp() } }.keyboardShortcut(.defaultAction)
                Button("No, keep them in Files", role: .cancel) {}
            } message: {
                Text("They are copied into this app first, so nothing disappears here. They take up the same space until you have saved your memories. If you delete the app, they are gone.")
            }
    }
}
