import MapKit
import SwiftUI
import UIKit

struct TrackingView: View {
    @Bindable var model: TrackingViewModel
    @State private var camera: MapCameraPosition = .userLocation(fallback: .automatic)
    @State private var showingHistory = false
    @State private var showingSettings = false
    @State private var confirmingStop = false
    @Namespace private var mapScope

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                map
                    .ignoresSafeArea(edges: .top)

                VStack(spacing: 16) {
                    if model.permissionNeeded {
                        permissionBanner
                    }
                    mapButtons
                    statsPanel
                    recordButton
                }
                .padding()
            }
            // The controls live outside the Map, so they need its scope to know
            // which map they drive.
            .mapScope(mapScope)
            .navigationTitle("Caminata")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showingSettings = true
                    } label: {
                        Label("Ajustes", systemImage: "gearshape")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingHistory = true
                    } label: {
                        Label("Historial", systemImage: "list.bullet")
                    }
                }
            }
        }
        .onAppear { model.onAppear() }
        .sheet(isPresented: $showingHistory) {
            HistoryView(model: model.makeHistoryModel())
        }
        .sheet(isPresented: $showingSettings) {
            SettingsView(model: model)
        }
        .sheet(item: $model.export) { export in
            WalkSummaryView(export: export, emailBody: model.emailBody(for: export))
        }
        .overlay {
            if model.isExporting {
                ProgressView("Dibujando tu recorrido")
                    .padding(24)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
            }
        }
        .alert("Caminata", isPresented: errorBinding) {
            Button("Entendido", role: .cancel) {}
        } message: {
            Text(model.errorMessage ?? "")
        }
    }

    private var map: some View {
        Map(position: $camera, scope: mapScope) {
            UserAnnotation()

            ForEach(Array(model.segments.enumerated()), id: \.offset) { _, segment in
                if segment.count > 1 {
                    // The same pale outline the exported image has, so the
                    // line reads over parks and dense streets alike.
                    MapPolyline(coordinates: segment)
                        .stroke(.white.opacity(0.9), style: StrokeStyle(lineWidth: 10, lineCap: .round, lineJoin: .round))
                    MapPolyline(coordinates: segment)
                        .stroke(
                            RouteColor.color(from: model.settings.routeColorHex),
                            style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round)
                        )
                }
            }

            if let start = model.coordinates.first {
                Annotation("Inicio", coordinate: start) {
                    Circle()
                        .fill(.green)
                        .overlay(Circle().strokeBorder(.white, lineWidth: 3))
                        .frame(width: 16, height: 16)
                }
            }
        }
        // No built-in controls: the map runs up under the navigation bar, so
        // MapKit's top-trailing corner is the screen's, and its buttons landed
        // under the status bar and on top of the history button.
        .mapControls {}
    }

    /// Bottom-trailing, just above the figures: clear of the toolbar, and where
    /// a thumb already is.
    private var mapButtons: some View {
        HStack {
            Spacer()
            VStack(spacing: 10) {
                MapCompass(scope: mapScope)
                MapUserLocationButton(scope: mapScope)
            }
            .buttonBorderShape(.circle)
        }
    }

    /// The elapsed time is what gets glanced at mid-walk, so it leads, big
    /// and at full contrast; the distance sits beside it, smaller.
    private var statsPanel: some View {
        HStack(alignment: .center, spacing: 0) {
            VStack(spacing: 2) {
                Text(WalkFormatting.duration(model.elapsed))
                    .font(.system(size: 44, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(model.isPaused ? Color.orange : Color.primary)
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                Group {
                    if model.isWaitingForFix {
                        Label("Buscando GPS…", systemImage: "location.magnifyingglass")
                    } else {
                        Text(model.isPaused ? "En pausa" : "Tiempo")
                    }
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)

            divider

            VStack(spacing: 2) {
                Text(WalkFormatting.distance(model.stats.distance))
                    .font(.headline.monospacedDigit())
                    .lineLimit(1)
                Text("Distancia")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .frame(width: 110)
        }
        .padding(.vertical, 12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
        // Without this the panel takes every point the ZStack will give it,
        // which is the whole screen.
        .fixedSize(horizontal: false, vertical: true)
    }

    /// A bare Divider stretches to whatever height it is offered, and in an
    /// HStack that is however tall the stack is allowed to be.
    private var divider: some View {
        Divider().frame(height: 44)
    }

    /// Idle: one button to start. Recording: pause or resume beside stop, so
    /// the button that ends the walk is never the one that just changed.
    @ViewBuilder
    private var recordButton: some View {
        if model.isRecording {
            HStack(spacing: 12) {
                Button {
                    model.togglePause()
                } label: {
                    Label(
                        model.isPaused ? "Reanudar" : "Pausar",
                        systemImage: model.isPaused ? "play.fill" : "pause.fill"
                    )
                    .font(.title3.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                }
                .buttonStyle(.borderedProminent)
                .tint(model.isPaused ? .green : .orange)

                Button {
                    confirmingStop = true
                } label: {
                    Label("Detener", systemImage: "stop.fill")
                        .font(.title3.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                // Stopping cannot be undone and sits right beside Pause, so a
                // slip of the thumb must not end the walk.
                .confirmationDialog("¿Terminar la caminata?", isPresented: $confirmingStop, titleVisibility: .visible) {
                    Button("Terminar", role: .destructive) { model.stop() }
                    Button("Seguir caminando", role: .cancel) {}
                } message: {
                    Text("Se dibuja el mapa y ya no se puede seguir sumando a esta caminata.")
                }
            }
        } else {
            Button {
                model.start()
            } label: {
                Label("Empezar", systemImage: "play.fill")
                    .font(.title3.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
            }
            .buttonStyle(.borderedProminent)
            .tint(.green)
            .disabled(model.permissionNeeded)
        }
    }

    private var permissionBanner: some View {
        VStack(spacing: 8) {
            Text("Caminata necesita tu ubicación para registrar el recorrido.")
                .font(.footnote)
                .multilineTextAlignment(.center)
            Button("Abrir Ajustes") {
                guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
                UIApplication.shared.open(url)
            }
            .font(.footnote.weight(.semibold))
        }
        .padding()
        .frame(maxWidth: .infinity)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
    }

    private var errorBinding: Binding<Bool> {
        Binding(
            get: { model.errorMessage != nil },
            set: { presented in if !presented { model.errorMessage = nil } }
        )
    }
}

#Preview {
    TrackingView(model: TrackingViewModel())
}
