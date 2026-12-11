import SwiftUI

struct HistoryView: View {
    @State var model: HistoryViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var pendingDeletion: [WalkMetadata]?
    @State private var renaming: WalkMetadata?
    @State private var newName = ""

    var body: some View {
        NavigationStack {
            Group {
                if model.walks.isEmpty {
                    ContentUnavailableView(
                        "Todavía no hay caminatas",
                        systemImage: "figure.walk",
                        description: Text("Las caminatas que termines aparecen acá.")
                    )
                } else {
                    list
                }
            }
            .navigationTitle("Historial")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Listo") { dismiss() }
                }
            }
            .overlay {
                if model.isExporting {
                    ProgressView("Dibujando tu recorrido")
                        .padding(24)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
                }
            }
        }
        .onAppear { model.load() }
        .sheet(item: $model.export) { export in
            WalkSummaryView(export: export, emailBody: model.emailBody(for: export))
        }
        // Deleting also removes the walk from the web, and nothing brings it
        // back, so a swipe alone is not enough.
        .confirmationDialog(
            "¿Borrar esta caminata?",
            isPresented: Binding(get: { pendingDeletion != nil }, set: { if !$0 { pendingDeletion = nil } }),
            titleVisibility: .visible
        ) {
            Button("Borrar", role: .destructive) {
                guard let doomed = pendingDeletion else { return }
                pendingDeletion = nil
                Task { await model.delete(doomed) }
            }
            Button("Cancelar", role: .cancel) { pendingDeletion = nil }
        } message: {
            Text("Se borra del teléfono y de la web. No se puede deshacer.")
        }
        .alert(
            "Renombrar",
            isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })
        ) {
            TextField("Nombre", text: $newName)
            Button("Guardar") {
                guard let walk = renaming else { return }
                renaming = nil
                Task { await model.rename(walk, to: newName) }
            }
            Button("Cancelar", role: .cancel) { renaming = nil }
        } message: {
            Text("Vacío vuelve a la fecha. El nombre nuevo también llega a la web.")
        }
        .alert("Caminata", isPresented: errorBinding) {
            Button("Entendido", role: .cancel) {}
        } message: {
            Text(model.errorMessage ?? "")
        }
    }

    private var list: some View {
        List {
            ForEach(model.sections) { section in
                Section {
                    ForEach(section.walks) { walk in
                        Button {
                            Task { await model.open(walk) }
                        } label: {
                            row(for: walk)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button {
                                newName = walk.name ?? ""
                                renaming = walk
                            } label: {
                                Label("Renombrar", systemImage: "pencil")
                            }
                            Button(role: .destructive) {
                                pendingDeletion = [walk]
                            } label: {
                                Label("Borrar", systemImage: "trash")
                            }
                        }
                    }
                    .onDelete { offsets in
                        pendingDeletion = offsets.map { section.walks[$0] }
                    }
                } header: {
                    HStack {
                        Text(section.title)
                        Spacer()
                        Text(WalkFormatting.distance(section.distance))
                            .monospacedDigit()
                    }
                }
            }
        }
    }

    private func row(for walk: WalkMetadata) -> some View {
        HStack(spacing: 12) {
            RouteThumbnailView(thumbnail: model.thumbnails[walk.id])
                .frame(width: 48, height: 48)
                .task { model.loadThumbnail(for: walk.id) }

            VStack(alignment: .leading, spacing: 3) {
                Text(WalkFormatting.displayName(for: walk))
                    .font(.headline)
                    .lineLimit(2)
                Text(subtitle(for: walk))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    /// The date is always there: a walk named after a suburb says where, not when.
    private func subtitle(for walk: WalkMetadata) -> String {
        var parts = [walk.startedAt.formatted(.dateTime.day().month(.abbreviated).hour().minute())]
        if let distance = walk.distance {
            parts.append(WalkFormatting.distance(distance))
        }
        if let duration = walk.duration {
            parts.append(WalkFormatting.duration(duration))
        }
        return parts.joined(separator: " · ")
    }

    private var errorBinding: Binding<Bool> {
        Binding(
            get: { model.errorMessage != nil },
            set: { presented in if !presented { model.errorMessage = nil } }
        )
    }
}

/// The route as a small line drawing, in the colour it was recorded in.
struct RouteThumbnailView: View {
    let thumbnail: RouteThumbnail?

    var body: some View {
        RoundedRectangle(cornerRadius: 10)
            .fill(Color(.secondarySystemBackground))
            .overlay {
                if let thumbnail {
                    Canvas { context, size in
                        let inset: CGFloat = 7
                        let side = min(size.width, size.height) - inset * 2
                        var path = Path()
                        for stretch in thumbnail.stretches {
                            guard let first = stretch.first else { continue }
                            let place = { (p: CGPoint) in CGPoint(x: inset + p.x * side, y: inset + p.y * side) }
                            path.move(to: place(first))
                            for point in stretch.dropFirst() { path.addLine(to: place(point)) }
                        }
                        context.stroke(
                            path,
                            with: .color(RouteColor.color(from: thumbnail.colorHex ?? RouteColor.default)),
                            style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round)
                        )
                    }
                }
            }
            .accessibilityHidden(true)
    }
}
