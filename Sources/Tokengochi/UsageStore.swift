import Foundation
import Observation
import TokengochiKit

@Observable
@MainActor
final class UsageStore {
    private(set) var vitals: Vitals
    private(set) var updatedAt: Date?
    private(set) var sessionResetsAt: Date?
    private(set) var weeklyResetsAt: Date?
    private(set) var model: String?
    private(set) var effortLevel: String?
    private(set) var fastMode: Bool?
    private(set) var isActive = false

    /// Updated only while the popover is visible so relative time labels stay fresh
    /// without waking the app in the background.
    private var displayNow = Date()

    @ObservationIgnored private let session: PetSession
    @ObservationIgnored private let watchDisk: Bool
    @ObservationIgnored private var activeTimer: Timer?
    @ObservationIgnored private var fallbackIdleTimer: Timer?
    @ObservationIgnored private var directoryWatcher: DispatchSourceFileSystemObject?
    @ObservationIgnored private var lastSnapshotStamp: SnapshotFileStamp?

    private static let activeDisplayInterval: TimeInterval = 15
    private static let fallbackIdleInterval: TimeInterval = 60

    init(store: SnapshotStore = DiskSnapshotStore()) {
        session = PetSession(store: store)
        watchDisk = store is DiskSnapshotStore
        var placeholder = PetState()
        vitals = PetEngine.update(snapshot: nil, state: &placeholder)
        refresh()
        if watchDisk {
            startDirectoryWatcher()
        }
    }

    deinit {
        activeTimer?.invalidate()
        fallbackIdleTimer?.invalidate()
        directoryWatcher?.cancel()
    }

    func setActive(_ active: Bool) {
        guard active != isActive else { return }
        isActive = active
        if active {
            displayNow = Date()
            refresh()
            startActiveDisplayTimer()
        } else {
            activeTimer?.invalidate()
            activeTimer = nil
        }
    }

    func revive() {
        session.revive()
        refresh()
    }

    func refresh() {
        if watchDisk {
            lastSnapshotStamp = Self.currentSnapshotStamp()
        }
        let (nextVitals, snapshot) = session.refresh()
        if vitals != nextVitals { vitals = nextVitals }

        if let snapshot {
            let nextUpdatedAt = Date(timeIntervalSince1970: snapshot.updatedAt)
            let nextSessionResetsAt = snapshot.sessionResetsAt.map { Date(timeIntervalSince1970: $0) }
            let nextWeeklyResetsAt = snapshot.weeklyResetsAt.map { Date(timeIntervalSince1970: $0) }

            if updatedAt != nextUpdatedAt { updatedAt = nextUpdatedAt }
            if sessionResetsAt != nextSessionResetsAt { sessionResetsAt = nextSessionResetsAt }
            if weeklyResetsAt != nextWeeklyResetsAt { weeklyResetsAt = nextWeeklyResetsAt }
            if model != snapshot.model { model = snapshot.model }
            if effortLevel != snapshot.effortLevel { effortLevel = snapshot.effortLevel }
            if fastMode != snapshot.fastMode { fastMode = snapshot.fastMode }
        }
    }

    var sessionResetText: String? { Self.resetText(for: sessionResetsAt, relativeTo: displayNow) }

    var weeklyResetText: String? { Self.resetText(for: weeklyResetsAt, relativeTo: displayNow) }

    private static func resetText(for date: Date?, relativeTo now: Date) -> String? {
        guard let date else { return nil }
        return TimeFormatting.countdown(secondsRemaining: Int(date.timeIntervalSince(now)))
    }

    var freshnessText: String {
        guard let updatedAt else { return "no data yet. start a Claude Code session" }
        return TimeFormatting.freshness(secondsAgo: Int(displayNow.timeIntervalSince(updatedAt)))
    }

    private func startActiveDisplayTimer() {
        activeTimer?.invalidate()
        let timer = Timer.scheduledTimer(withTimeInterval: Self.activeDisplayInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isActive else { return }
                self.displayNow = Date()
            }
        }
        timer.tolerance = 3
        activeTimer = timer
    }

    private func startDirectoryWatcher() {
        try? AppPaths.ensureSupportDirectory()
        let fd = open(AppPaths.supportDirectory.path, O_EVTONLY)
        guard fd >= 0 else {
            startFallbackIdleTimer()
            return
        }

        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .rename, .delete, .extend],
            queue: DispatchQueue.global(qos: .utility)
        )
        source.setEventHandler { [weak self] in
            let stamp = Self.currentSnapshotStamp()
            Task { @MainActor [weak self] in
                guard let self else { return }
                guard stamp != self.lastSnapshotStamp else { return }
                self.displayNow = Date()
                self.refresh()
            }
        }
        source.setCancelHandler {
            close(fd)
        }
        directoryWatcher = source
        source.resume()
    }

    private func startFallbackIdleTimer() {
        fallbackIdleTimer?.invalidate()
        let timer = Timer.scheduledTimer(withTimeInterval: Self.fallbackIdleInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                let stamp = Self.currentSnapshotStamp()
                guard stamp != self.lastSnapshotStamp else { return }
                self.refresh()
            }
        }
        timer.tolerance = 10
        fallbackIdleTimer = timer
    }

    private struct SnapshotFileStamp: Equatable, Sendable {
        let modifiedAt: Date?
        let fileSize: Int?
    }

    private nonisolated static func currentSnapshotStamp() -> SnapshotFileStamp? {
        let values = try? AppPaths.snapshotFile.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
        guard let values else { return nil }
        return SnapshotFileStamp(modifiedAt: values.contentModificationDate, fileSize: values.fileSize)
    }
}
