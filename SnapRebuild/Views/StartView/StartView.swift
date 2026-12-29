import SwiftUI

struct StartView: View {
    @Environment(Library.self) private var library
    @State private var isPicking = false
    @State private var showsGuide = false
    @State private var showsDownload = false

    var body: some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: "photo.stack.fill")
                .font(.system(size: 72))
                .foregroundStyle(.black)
                .frame(width: 148, height: 148)
                .background(Color.brand, in: .rect(cornerRadius: 36))
                .accessibilityHidden(true)
            Text("Your Snapchat memories, back together")
                .font(.largeTitle.bold())
                .multilineTextAlignment(.center)
                .padding(.top, 24)
            Text("With text, date and place. Your photos never leave this phone.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Spacer()
            cleanFirst
            Button("Add ZIP files") { isPicking = true }
                .buttonStyle(PrimaryButtonStyle())
            Button("Download from Snapchat") { showsDownload = true }
                .buttonStyle(SecondaryButtonStyle())
            Button("How to get your files") { showsGuide = true }
                .font(.headline)
                .frame(minHeight: 44)
        }
        .padding(24)
        .filePicker(isPresented: $isPicking) { await library.add($0) }
        .sheet(isPresented: $showsGuide) { GuideView() }
        .fullScreenCover(isPresented: $showsDownload) { DownloadView() }
    }

    private var cleanFirst: some View {
        VStack(alignment: .leading, spacing: 8) {
            if FreeSpace.isLow, let free = FreeSpace.bytes {
                Label("Only \(free.formatted(.byteCount(style: .file))) free. Clean up first, or your memories may not fit.",
                      systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            } else {
                Text("Recommended first, but not required").foregroundStyle(.secondary)
            }
            CleanPrompt()
        }
        .font(.subheadline.bold())
        .padding(.bottom, 8)
    }
}
