import Foundation
import SnapCore
import UIKit
import UserNotifications

struct Download: Identifiable {
    enum State: Equatable { case queued, running, waiting, stopped, failed(Failure), done(URL) }
    enum Failure { case linkTooOld, notWhole, notSaved, noSpace, stoppedTooOften }

    let id = UUID()
    let name: String
    var state = State.running
    var received: Int64 = 0
    var total: Int64 = 0
    var resumeData: Data?
    var tries = 0
    /// Set for those in the queue, which get a new link once if the first is too old.
    var canGetNewLink = false
}

/// Downloads ZIPs straight into the app. Uses a background session, so it goes on when the app is left, and continues where it stopped after a failure.
@Observable
@MainActor
final class SnapchatDownloader: NSObject {
    static let shared = SnapchatDownloader()
    nonisolated static let sessionID = "app.snaprebuild.SnapRebuild.downloads"

    private static let maxTries = 5

    private(set) var downloads: [Download] = [] {
        didSet { rememberQueue() }
    }
    /// The names that wait for their turn, in case the app is closed meanwhile.
    @ObservationIgnored private var queue = Stored<[String]>("downloadQueue", default: [])
    @ObservationIgnored private var tasks: [UUID: URLSessionDownloadTask] = [:]
    @ObservationIgnored private var backgroundEvents: CheckedContinuation<Void, Never>?
    @ObservationIgnored private var session: URLSession!

    private override init() {
        super.init()
        downloads = queue.value.map { Download(name: $0, state: .failed(.stoppedTooOften)) }
        let configuration = URLSessionConfiguration.background(withIdentifier: Self.sessionID)
        configuration.sessionSendsLaunchEvents = true
        configuration.isDiscretionary = false
        // One at a time, so there are whole files even if the rest never finish.
        configuration.httpMaximumConnectionsPerHost = 1
        // Cookies are given per request and never stored here.
        configuration.httpCookieStorage = nil
        session = URLSession(configuration: configuration, delegate: self, delegateQueue: .main)
        Task { await reconnect() }
    }

    var isDownloading: Bool { downloads.contains { [.queued, .running, .waiting].contains($0.state) } }

    private func rememberQueue() {
        let names = downloads.filter { $0.state == .queued }.map(\.name)
        if names != queue.value { queue.value = names }
    }

    /// Gets a new id when it starts.
    var nextQueued: Download? { downloads.first { $0.state == .queued } }

    func state(of name: String) -> Download.State? { downloads.first { $0.name == name }?.state }

    /// They start one at a time, when someone gets a link for `nextQueued` and calls `start`.
    func enqueue(_ names: [String]) {
        downloads.removeAll { names.contains($0.name) }
        downloads += names.map { Download(name: $0, state: .queued, canGetNewLink: true) }
        askToNotify()
    }

    func failToStart(_ id: UUID) {
        change(id) { $0.state = .failed(.stoppedTooOften) }
        notifyWhenDone()
    }

    private func askToNotify() {
        Task { _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) }
    }

    func start(_ request: URLRequest, name: String) {
        askToNotify()
        guard !downloads.contains(where: { $0.name == name && ($0.state == .running || $0.state == .waiting) }) else { return }
        var download = Download(name: name)
        if let index = downloads.firstIndex(where: { $0.name == name }) {
            download.canGetNewLink = downloads[index].canGetNewLink
            downloads[index] = download
        } else {
            downloads.append(download)
        }
        run(session.downloadTask(with: request), for: download.id)
    }

    func pause(_ id: UUID) {
        guard let task = tasks[id] else { return }
        change(id) { $0.state = .stopped }
        task.cancel { data in
            Task { @MainActor in
                self.change(id) { $0.resumeData = data }
            }
        }
    }

    func resume(_ id: UUID) {
        guard let download = downloads.first(where: { $0.id == id }), let data = download.resumeData else { return }
        change(id) {
            $0.state = .running
            $0.resumeData = nil
        }
        run(session.downloadTask(withResumeData: data), for: id)
    }

    func remove(_ id: UUID) {
        tasks.removeValue(forKey: id)?.cancel()
        downloads.removeAll { $0.id == id }
    }

    var failed: [Download] {
        downloads.filter { if case .failed = $0.state { true } else { false } }
    }

    var waitsForSpace: Bool { failed.contains { $0.state == .failed(.noSpace) } }

    /// Removes everything that is not finished.
    func stopAll() {
        for download in downloads { if case .done = download.state { continue } else { remove(download.id) } }
    }

    /// Finished ZIPs that have not been opened yet.
    var finished: [URL] {
        downloads.compactMap { if case .done(let zip) = $0.state { zip } else { nil } }
    }

    func forgetFinished() {
        let finished = Set(finished)
        downloads.removeAll { if case .done(let zip) = $0.state { finished.contains(zip) } else { false } }
    }

    func finishBackgroundEvents() async {
        await withCheckedContinuation { backgroundEvents = $0 }
        // iOS lets the app run for a moment, which may be enough to start the next one.
        while nextQueued != nil, !downloads.contains(where: { $0.state == .running }), !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(500))
        }
    }

    /// Finds the downloads that went on while the app was closed.
    private func reconnect() async {
        for task in await session.allTasks where task.state != .completed { _ = id(of: task) }
    }

    private func run(_ task: URLSessionDownloadTask, for id: UUID) {
        task.taskDescription = downloads.first { $0.id == id }?.name
        tasks[id] = task
        task.resume()
    }

    /// iOS only shows it when the app is not open.
    private func notifyWhenDone() {
        guard !downloads.isEmpty, !isDownloading else { return }
        notify()
    }

    func notify() {
        let isComplete = failed.isEmpty && finished.count == downloads.count
        let content = UNMutableNotificationContent()
        if isDownloading {
            content.title = String(localized: "\(finished.count) of \(downloads.count) downloaded")
            content.body = String(localized: "Open the app to start the next one.")
        } else if isComplete {
            content.title = String(localized: "All ZIP files are downloaded")
            content.body = String(localized: "Open the app to see your memories.")
        } else if waitsForSpace {
            content.title = String(localized: "\(finished.count) of \(downloads.count) downloaded")
            content.body = String(localized: "Save and delete them to make room for the rest.")
        } else {
            content.title = String(localized: "Some downloads stopped")
            content.body = String(localized: "Open the app to try again.")
        }
        content.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "downloads", content: content, trigger: nil))
    }

    private static var freeSpace: Int64 {
        #if DEBUG
        let pretended = Int64(UserDefaults.standard.integer(forKey: "freeSpace"))
        if pretended > 0 { return pretended }
        #endif
        let values = try? URL.applicationSupportDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        guard let free = values?.volumeAvailableCapacityForImportantUsage, free > 0 else { return .max }
        return free
    }

    /// The memories are in both the ZIP and Photos until the ZIP is deleted, so there has to be room for them twice.
    /// The first ZIP may use all the space, since nothing can be done without it.
    private var hasRoom: Bool {
        let counted = downloads.filter { if case .failed = $0.state { false } else { $0.total > 0 } }
        let left = counted.reduce(0) { $0 + max($1.total - $1.received, 0) }
        let saving = counted.count > 1 ? counted.reduce(0) { $0 + $1.total } : 0
        return left + saving <= Self.freeSpace
    }

    /// Those that have not started wait too, so the ZIPs come in order.
    private func waitForSpace(_ task: URLSessionTask) {
        let current = id(of: task)
        for download in downloads where download.id == current || download.state == .queued || (download.state == .running && download.received == 0) {
            change(download.id) { $0.state = .failed(.noSpace) }
            tasks.removeValue(forKey: download.id)?.cancel()
        }
        notifyWhenDone()
    }

    private func change(_ id: UUID?, _ change: (inout Download) -> Void) {
        guard let index = downloads.firstIndex(where: { $0.id == id }) else { return }
        change(&downloads[index])
    }

    /// Tasks from before the app was closed are added to the list the first time they are heard of.
    private func id(of task: URLSessionTask) -> UUID? {
        if let id = tasks.first(where: { $0.value == task })?.key { return id }
        guard let task = task as? URLSessionDownloadTask, let name = task.taskDescription,
              !downloads.contains(where: { $0.name == name }) else { return nil }
        var download = Download(name: name)
        download.received = task.countOfBytesReceived
        download.total = task.countOfBytesExpectedToReceive
        downloads.append(download)
        tasks[download.id] = task
        return download.id
    }

    /// Snapchat answers with a small page when a link is too old, so the status and the ZIP itself are checked.
    private func keep(_ file: URL, from task: URLSessionDownloadTask) -> Download.State {
        guard (200..<300).contains((task.response as? HTTPURLResponse)?.statusCode ?? 0) else { return .failed(.linkTooOld) }
        guard SnapExport.isReadable(file) else { return .failed(.notWhole) }
        guard let zip = try? ZipStore.receive(file, name: task.taskDescription ?? file.lastPathComponent) else { return .failed(.notSaved) }
        return .done(zip)
    }

    private func finish(_ task: URLSessionTask, error: (any Error)?) {
        guard let id = id(of: task), let download = downloads.first(where: { $0.id == id }) else { return }
        tasks[id] = nil
        defer { notifyWhenDone() }
        guard let error, download.state != .stopped else { return }
        let resumeData = (error as NSError).userInfo[NSURLSessionDownloadTaskResumeData] as? Data
        guard resumeData != nil, download.tries < Self.maxTries else {
            return change(id) {
                $0.state = .failed(.stoppedTooOften)
                $0.resumeData = resumeData
            }
        }
        change(id) {
            $0.state = .waiting
            $0.resumeData = resumeData
            $0.tries += 1
        }
        Task {
            // In the background there is no time to wait.
            if UIApplication.shared.applicationState == .active { try? await Task.sleep(for: .seconds(3)) }
            if downloads.first(where: { $0.id == id })?.state == .waiting { resume(id) }
        }
    }
}

// The session uses the main queue, so the callbacks already are on the main actor.
extension SnapchatDownloader: URLSessionDownloadDelegate {
    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData written: Int64,
                                totalBytesWritten received: Int64, totalBytesExpectedToWrite total: Int64) {
        MainActor.assumeIsolated {
            var isSizeNew = false
            change(id(of: downloadTask)) {
                isSizeNew = $0.total != total
                $0.received = received
                $0.total = total
            }
            if isSizeNew, !hasRoom { waitForSpace(downloadTask) }
        }
    }

    /// The file is deleted when this returns, so it has to be moved right away.
    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo file: URL) {
        MainActor.assumeIsolated {
            let state = keep(file, from: downloadTask)
            change(id(of: downloadTask)) {
                let getsNewLink = state == .failed(.linkTooOld) && $0.canGetNewLink
                $0.state = getsNewLink ? .queued : state
                if getsNewLink { $0.canGetNewLink = false }
            }
        }
    }

    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        MainActor.assumeIsolated { finish(task, error: error) }
    }

    nonisolated func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        MainActor.assumeIsolated {
            backgroundEvents?.resume()
            backgroundEvents = nil
        }
    }
}
