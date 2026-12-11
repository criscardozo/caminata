import Foundation

enum WalkUploaderError: LocalizedError {
    case signedOut

    var errorDescription: String? {
        "Esa caminata también está en la web. Iniciá sesión para poder borrarla de los dos lados."
    }
}

/// Gets finished walks to Firestore, and keeps trying.
///
/// A walk is stopped wherever the walk ended, which is exactly where there is
/// most likely to be no signal, so a failed upload is not an error to report
/// -- it is a walk to send later. The store records when each walk made it,
/// and anything without that mark is retried the next time the app opens with
/// somebody signed in.
@MainActor
final class WalkUploader {
    /// A backlog is sent newest first and in bounded batches, so reopening the
    /// app after a long spell offline does not turn into a stampede.
    static let backlogLimit = 20

    private let store: WalkStore
    private let sync: WalkSyncing

    private(set) var pendingCount = 0
    var onChange: (() -> Void)?

    init(store: WalkStore, sync: WalkSyncing) {
        self.store = store
        self.sync = sync
    }

    var canUpload: Bool { sync.canUpload }

    /// Sends one walk. Returns false when it did not make it, which is a
    /// normal outcome rather than a failure worth interrupting anyone over.
    @discardableResult
    func upload(_ walk: Walk) async -> Bool {
        await send(walk) == .uploaded
    }

    private enum Outcome {
        case uploaded
        /// Not reachable, or not signed in: the next walk would fail too.
        case failed
        /// Turned down for this walk alone; the next one may well go.
        case rejected
    }

    private func send(_ walk: Walk) async -> Outcome {
        defer { refreshPendingCount() }
        guard sync.canUpload else { return .failed }
        do {
            let metadata = (try? store.loadMetadata(walk.id)) ?? walk.metadata
            try await sync.upload(walk, includeName: metadata.uploadedAt == nil || metadata.nameNeedsSync == true)
            try store.markUploaded(walkID: walk.id, at: Date())
            return .uploaded
        } catch is WalkRejected {
            return .rejected
        } catch {
            return .failed
        }
    }

    /// Removes a walk from both sides. The cloud copy goes first: if that
    /// fails there is no signal, and deleting locally anyway would strand a
    /// copy on the web that nothing can ever reach again.
    func delete(_ metadata: WalkMetadata) async throws {
        if metadata.uploadedAt != nil {
            // Signed out, the cloud copy cannot be reached, and deleting only
            // the local one would strand it on the web for good.
            guard sync.canUpload else { throw WalkUploaderError.signedOut }
            try await sync.delete(walkID: metadata.id)
        }
        try store.delete(walkID: metadata.id)
        refreshPendingCount()
    }

    /// Walks the cloud does not have, or has an outdated copy of, newest
    /// first. A walk with no fixes has nothing to send, so it is not waiting
    /// for anything.
    func pending() -> [WalkMetadata] {
        let walks = (try? store.listWalks()) ?? []
        return walks.filter {
            $0.needsUpload && (try? store.loadPoints($0.id).isEmpty) == false
        }
    }

    func refreshPendingCount() {
        pendingCount = pending().count
        onChange?()
    }

    /// Works through the backlog, stopping at the first failure: if one upload
    /// could not go out, the next one will not either. A walk Firestore turned
    /// down is skipped instead, so it cannot hold back every walk older than it.
    func uploadPending() async {
        guard sync.canUpload else {
            refreshPendingCount()
            return
        }
        for metadata in pending().prefix(Self.backlogLimit) {
            guard let walk = try? store.loadWalk(metadata.id) else { continue }
            if await send(walk) == .failed { return }
        }
    }
}
