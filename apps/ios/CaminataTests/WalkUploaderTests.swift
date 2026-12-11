import XCTest
@testable import Caminata

@MainActor
final class WalkUploaderTests: XCTestCase {
    private var root: URL!
    private var store: WalkStore!
    private var sync: StubSync!
    private var uploader: WalkUploader!

    override func setUp() async throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("WalkUploaderTests-\(UUID().uuidString)", isDirectory: true)
        store = WalkStore(root: root)
        sync = StubSync()
        uploader = WalkUploader(store: store, sync: sync)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: root)
    }

    /// Records a finished walk the way the recorder would, and hands it back.
    @discardableResult
    private func storeFinishedWalk(startedAt: Date = TestRoute.start) throws -> Walk {
        let points = TestRoute.lShaped()
        var metadata = try store.createWalk(startedAt: startedAt)
        for point in points {
            try store.append(point, to: metadata.id)
        }
        let endedAt = points[points.count - 1].timestamp
        metadata = try store.finish(
            walkID: metadata.id,
            endedAt: endedAt,
            stats: WalkStats.compute(from: points, endedAt: endedAt)
        )
        return Walk(metadata: metadata, points: points)
    }

    func testAnUploadedWalkIsMarkedSoItIsNotSentTwice() throws {
        let walk = try storeFinishedWalk()

        let sent = runUpload(walk)

        XCTAssertTrue(sent)
        XCTAssertEqual(sync.uploaded.count, 1)
        XCTAssertNotNil(try store.loadMetadata(walk.id).uploadedAt)
        XCTAssertTrue(uploader.pending().isEmpty)
    }

    func testAFailedUploadLeavesTheWalkQueuedRatherThanLosingIt() throws {
        let walk = try storeFinishedWalk()
        sync.failure = URLError(.notConnectedToInternet)

        let sent = runUpload(walk)

        XCTAssertFalse(sent)
        XCTAssertNil(try store.loadMetadata(walk.id).uploadedAt)
        XCTAssertEqual(uploader.pending().count, 1)
    }

    func testWalksRecordedWhileSignedOutAreSentOnceSigningInMakesItPossible() throws {
        try storeFinishedWalk(startedAt: TestRoute.start)
        try storeFinishedWalk(startedAt: TestRoute.start.addingTimeInterval(7200))
        sync.canUpload = false

        runPending()
        XCTAssertTrue(sync.uploaded.isEmpty)
        XCTAssertEqual(uploader.pending().count, 2)

        sync.canUpload = true
        runPending()

        XCTAssertEqual(sync.uploaded.count, 2)
        XCTAssertTrue(uploader.pending().isEmpty)
    }

    func testTheBacklogStopsAtTheFirstFailureInsteadOfHammeringADeadConnection() throws {
        try storeFinishedWalk(startedAt: TestRoute.start)
        try storeFinishedWalk(startedAt: TestRoute.start.addingTimeInterval(7200))
        sync.failure = URLError(.timedOut)

        runPending()

        XCTAssertTrue(sync.uploaded.isEmpty)
        XCTAssertEqual(uploader.pending().count, 2)
    }

    func testAWalkFirestoreTurnsDownDoesNotHoldBackTheOlderOnes() throws {
        let older = try storeFinishedWalk(startedAt: TestRoute.start)
        let newer = try storeFinishedWalk(startedAt: TestRoute.start.addingTimeInterval(7200))
        sync.rejected = [newer.id]

        runPending()

        XCTAssertEqual(sync.uploaded.map(\.id), [older.id])
        // Still queued: a later build or rules change may let it through.
        XCTAssertEqual(uploader.pending().map(\.id), [newer.id])
    }

    func testAWalkStoppedBeforeItsFirstFixIsNotPending() throws {
        let metadata = try store.createWalk(startedAt: TestRoute.start)
        _ = try store.finish(walkID: metadata.id, endedAt: TestRoute.start.addingTimeInterval(5))

        uploader.refreshPendingCount()

        XCTAssertEqual(uploader.pendingCount, 0)
    }

    func testAPausedWalkUploadedBeforePausedTimeExistedGoesUpAgainWithoutItsName() throws {
        let walk = try storeFinishedWalk()
        _ = try store.pause(walkID: walk.id, at: TestRoute.start.addingTimeInterval(30))
        _ = try store.resume(walkID: walk.id, at: TestRoute.start.addingTimeInterval(90))
        try store.markUploaded(walkID: walk.id, at: Date(), format: 1)
        XCTAssertEqual(uploader.pending().map(\.id), [walk.id])

        runPending()

        XCTAssertEqual(sync.uploaded.map(\.id), [walk.id])
        // The web may have renamed it; a catch-up upload leaves the name be.
        XCTAssertEqual(sync.includedName, [false])
        XCTAssertTrue(uploader.pending().isEmpty)
    }

    func testAnUnpausedWalkFromBeforeIsNotSentAgain() throws {
        let walk = try storeFinishedWalk()
        try store.markUploaded(walkID: walk.id, at: Date(), format: 1)
        XCTAssertTrue(uploader.pending().isEmpty)
    }

    func testRenamingAnUploadedWalkSendsTheNewName() throws {
        let walk = try storeFinishedWalk()
        XCTAssertTrue(runUpload(walk))
        try store.rename(walkID: walk.id, to: "  Costanera  ")
        XCTAssertEqual(try store.loadMetadata(walk.id).name, "Costanera")

        runPending()

        XCTAssertEqual(sync.includedName, [true, true])
        XCTAssertTrue(uploader.pending().isEmpty)
    }

    func testAnUploadedWalkCannotBeDeletedWhileSignedOut() throws {
        let walk = try storeFinishedWalk()
        XCTAssertTrue(runUpload(walk))
        sync.canUpload = false

        XCTAssertThrowsError(try runDelete(store.loadMetadata(walk.id)))
        XCTAssertEqual(try store.listWalks().count, 1)
    }

    func testAWalkStillInProgressIsNotUploaded() throws {
        _ = try store.createWalk(startedAt: TestRoute.start)
        XCTAssertTrue(uploader.pending().isEmpty)

        runPending()
        XCTAssertTrue(sync.uploaded.isEmpty)
    }

    func testThePendingCountIsPublishedForTheUI() throws {
        try storeFinishedWalk()
        var notifications = 0
        uploader.onChange = { notifications += 1 }

        uploader.refreshPendingCount()

        XCTAssertEqual(uploader.pendingCount, 1)
        XCTAssertEqual(notifications, 1)
    }

    func testDeletingAnUploadedWalkClearsTheCloudCopyToo() throws {
        let walk = try storeFinishedWalk()
        XCTAssertTrue(runUpload(walk))

        let metadata = try store.loadMetadata(walk.id)
        XCTAssertNoThrow(try runDelete(metadata))

        XCTAssertEqual(sync.deleted, [walk.id])
        XCTAssertTrue(try store.listWalks().isEmpty)
    }

    func testAWalkThatNeverReachedTheCloudIsJustDeletedLocally() throws {
        let walk = try storeFinishedWalk()

        let metadata = try store.loadMetadata(walk.id)
        XCTAssertNoThrow(try runDelete(metadata))

        XCTAssertTrue(sync.deleted.isEmpty)
        XCTAssertTrue(try store.listWalks().isEmpty)
    }

    func testAFailedCloudDeleteKeepsTheWalkRatherThanStrandingItOnTheWeb() throws {
        let walk = try storeFinishedWalk()
        XCTAssertTrue(runUpload(walk))
        sync.deleteFailure = URLError(.notConnectedToInternet)

        let metadata = try store.loadMetadata(walk.id)
        XCTAssertThrowsError(try runDelete(metadata))

        // Still on the phone, so there is something left to retry with.
        XCTAssertEqual(try store.listWalks().count, 1)
    }

    // MARK: - Helpers

    private func runUpload(_ walk: Walk) -> Bool {
        var sent = false
        let done = expectation(description: "upload")
        Task { sent = await uploader.upload(walk); done.fulfill() }
        wait(for: [done], timeout: 5)
        return sent
    }

    private func runDelete(_ metadata: WalkMetadata) throws {
        var thrown: Error?
        let done = expectation(description: "delete")
        Task {
            do { try await uploader.delete(metadata) } catch { thrown = error }
            done.fulfill()
        }
        wait(for: [done], timeout: 5)
        if let thrown { throw thrown }
    }

    private func runPending() {
        let done = expectation(description: "pending")
        Task { await uploader.uploadPending(); done.fulfill() }
        wait(for: [done], timeout: 5)
    }
}
