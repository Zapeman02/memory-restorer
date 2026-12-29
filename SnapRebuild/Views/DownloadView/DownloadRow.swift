import SwiftUI

struct DownloadRow: View {
    let download: Download

    private let downloader = SnapchatDownloader.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 16) {
                Text(verbatim: download.name).font(.subheadline.bold()).lineLimit(1).truncationMode(.middle)
                Spacer()
                if case .done = download.state {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                } else if case .failed = download.state, download.resumeData == nil {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                } else {
                    if download.state == .running, download.received > 0 {
                        Button("Pause", systemImage: "pause.fill") { downloader.pause(download.id) }
                    } else if download.resumeData != nil, download.state != .waiting {
                        Button("Continue", systemImage: "arrow.clockwise") { downloader.resume(download.id) }
                    }
                    Button("Remove", systemImage: "xmark") { downloader.remove(download.id) }
                }
            }
            .labelStyle(.iconOnly)
            if download.total > 0, !isDone { ProgressView(value: min(Double(download.received) / Double(download.total), 1)).tint(.brand) }
            status.font(.footnote).foregroundStyle(.secondary)
        }
    }

    private var isDone: Bool { if case .done = download.state { true } else { false } }

    private var status: Text {
        let received = download.received.formatted(.byteCount(style: .file))
        let total = download.total.formatted(.byteCount(style: .file))
        return switch download.state {
        case .queued: Text("Waiting for its turn")
        case .running where download.received == 0: Text("Starting")
        case .running: download.total > 0 ? Text("\(received) of \(total)") : Text(verbatim: received)
        case .waiting: Text("Lost the connection. Trying again.")
        case .stopped: Text("Paused at \(received) of \(total)")
        case .done: Text("Downloaded")
        case .failed(.linkTooOld): Text("The link is too old. Download it again.")
        case .failed(.notWhole): Text("Not complete. Download it again.")
        case .failed(.notSaved): Text("Could not save")
        case .failed(.noSpace): Text("Waiting for space. Save and delete the first ones.")
        case .failed(.stoppedTooOften): Text("The download stopped. Try again.")
        }
    }
}
