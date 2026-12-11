import Foundation
import Observation

@MainActor
@Observable
final class HistoryViewModel {
    private(set) var walks: [WalkMetadata] = []
    /// Each walk's route reduced to a small drawing, filled in as rows appear.
    private(set) var thumbnails: [UUID: RouteThumbnail] = [:]

    /// The history grouped by calendar month, newest first, each with its
    /// total distance.
    struct MonthSection: Identifiable, Equatable {
        let id: Date
        let title: String
        let distance: Double
        let walks: [WalkMetadata]
    }

    var sections: [MonthSection] {
        Self.sections(for: walks)
    }

    static func sections(for walks: [WalkMetadata], calendar: Calendar = .current) -> [MonthSection] {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "es_AR")
        formatter.calendar = calendar
        formatter.setLocalizedDateFormatFromTemplate("MMMMyyyy")

        var order: [Date] = []
        var groups: [Date: [WalkMetadata]] = [:]
        for walk in walks {
            let month = calendar.dateInterval(of: .month, for: walk.startedAt)?.start ?? walk.startedAt
            if groups[month] == nil { order.append(month) }
            groups[month, default: []].append(walk)
        }
        return order.map { month in
            let members = groups[month] ?? []
            let title = formatter.string(from: month)
            return MonthSection(
                id: month,
                title: title.prefix(1).uppercased() + title.dropFirst(),
                distance: members.compactMap(\.distance).reduce(0, +),
                walks: members
            )
        }
    }
    private(set) var isExporting = false
    var export: WalkExport?
    var errorMessage: String?

    private let store: WalkStore
    private let exporter: WalkExporting
    private let uploader: WalkUploader?

    init(store: WalkStore, exporter: WalkExporting, uploader: WalkUploader? = nil) {
        self.store = store
        self.exporter = exporter
        self.uploader = uploader
    }

    func load() {
        do {
            walks = try store.listWalks().filter { !$0.isActive }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func loadThumbnail(for id: UUID) {
        guard thumbnails[id] == nil, let walk = try? store.loadWalk(id) else { return }
        thumbnails[id] = RouteThumbnail(walk: walk)
    }

    /// Renames on the phone and sends the new name up; with no signal it
    /// goes with the next upload.
    func rename(_ metadata: WalkMetadata, to name: String) async {
        do {
            let updated = try store.rename(walkID: metadata.id, to: name)
            if let index = walks.firstIndex(where: { $0.id == metadata.id }) {
                walks[index] = updated
            }
            await uploader?.uploadPending()
            load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func open(_ metadata: WalkMetadata) async {
        isExporting = true
        defer { isExporting = false }
        do {
            let walk = try store.loadWalk(metadata.id)
            guard !walk.points.isEmpty else {
                errorMessage = "Esa caminata no tiene posiciones registradas."
                return
            }
            var ready = try await exporter.export(walk)
            // A walk that reached the cloud can be opened on the web; one that
            // never did would link to a page with nothing to show.
            if metadata.uploadedAt != nil {
                ready.webURL = WebHistory.url(for: walk.id)
            }
            export = ready
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func emailBody(for export: WalkExport) -> String {
        exporter.emailBody(for: export.walk, webURL: export.webURL)
    }

    /// Deleting has to reach the cloud copy too, or a walk removed on the
    /// phone would sit on the web forever with nothing left to remove it.
    func delete(at offsets: IndexSet) async {
        await delete(offsets.map { walks[$0] })
    }

    func delete(_ doomed: [WalkMetadata]) async {
        var removed: [UUID] = []

        for metadata in doomed {
            do {
                if let uploader {
                    try await uploader.delete(metadata)
                } else {
                    try store.delete(walkID: metadata.id)
                }
                removed.append(metadata.id)
            } catch let error as WalkUploaderError {
                errorMessage = error.localizedDescription
            } catch {
                errorMessage = "No se pudo borrar esa caminata de la web. Probá de nuevo con conexión."
            }
        }

        walks.removeAll { removed.contains($0.id) }
    }
}
