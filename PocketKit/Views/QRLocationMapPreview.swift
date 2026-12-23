//
//  QRLocationMapPreview.swift
//  PocketKit
//
//  Interactive Apple Maps preview embedded in the Location QR template.
//  Online: native `MKMapView` bi-directionally synced with latitude/longitude
//  (click to place the pin; `My Location` fills from Core Location on demand only).
//  Offline: calm full-height placeholder — coordinate entry and QR generation
//  never depend on the network.
//

import SwiftUI
import MapKit
import AppKit

struct QRLocationMapPreview: View {
    @Bindable var viewModel: QRCodeViewModel

    @State private var reachability = QRNetworkReachability()
    @State private var locationHelper = QRLocationRequestHelper()
    @State private var mapTapNonce: Int = 0
    @State private var isLocating = false
    @State private var statusMessage: String?
    @State private var messageDismissTask: Task<Void, Never>?

    @Environment(\.colorScheme) private var colorScheme

    private static let localZoomMeters: CLLocationDistance = 1_000
    private static let closeZoomLatitudeDeltaThreshold: CLLocationDegrees = 0.015

    /// Validated map coordinate derived from the latitude/longitude text fields.
    fileprivate struct QRMapCoordinate: Equatable {
        let latitude: Double
        let longitude: Double

        var clCoordinate: CLLocationCoordinate2D {
            CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
        }
    }

    private var coordinate: QRMapCoordinate? {
        guard let lat = QRCodeService.parseLatitude(viewModel.locationLatitude),
              let lon = QRCodeService.parseLongitude(viewModel.locationLongitude) else {
            return nil
        }
        return QRMapCoordinate(latitude: lat.value, longitude: lon.value)
    }

    private var markerTitle: String {
        let trimmed = viewModel.locationLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Selected Location" : trimmed
    }

    private var hairlineBorder: Color {
        colorScheme == .light ? Color.black.opacity(0.18) : Color.white.opacity(0.10)
    }

    private var placeholderBackground: Color {
        colorScheme == .light ? Color.black.opacity(0.035) : Color.white.opacity(0.04)
    }

    var body: some View {
        Group {
            if reachability.isOnline {
                mapContent
            } else {
                offlinePlaceholder
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
        }
        .frame(maxWidth: .infinity, minHeight: 160, maxHeight: .infinity)
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(hairlineBorder, lineWidth: 1)
                .allowsHitTesting(false)
        )
        .onAppear {
            reachability.start()
        }
        .onDisappear {
            reachability.stop()
            locationHelper.cancel()
            isLocating = false
            messageDismissTask?.cancel()
            messageDismissTask = nil
        }
    }

    // MARK: - Online Map

    private var mapContent: some View {
        QRLocationMKMapView(
            coordinate: coordinate,
            markerTitle: markerTitle,
            forceLocalZoomNonce: viewModel.locationMapFocusNonce,
            mapTapNonce: mapTapNonce,
            localZoomMeters: Self.localZoomMeters,
            closeZoomLatitudeDeltaThreshold: Self.closeZoomLatitudeDeltaThreshold,
            onTapCoordinate: { tapped in
                placePin(at: tapped)
            }
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .topTrailing) {
            myLocationButton
                .padding(8)
        }
        .overlay(alignment: .bottom) {
            if let statusMessage {
                Text(statusMessage)
                    .font(.caption)
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(hairlineBorder, lineWidth: 1)
                    )
                    .padding(8)
                    .accessibilityLabel(statusMessage)
            }
        }
    }

    private var myLocationButton: some View {
        Button {
            requestMyLocation()
        } label: {
            Group {
                if isLocating {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Image(systemName: "location.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.primary)
                }
            }
            .frame(width: 28, height: 28)
            .background(.regularMaterial, in: Circle())
            .overlay(Circle().strokeBorder(hairlineBorder, lineWidth: 1))
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(isLocating)
        .help("My Location")
        .accessibilityLabel("My Location")
    }

    // MARK: - Offline Placeholder

    private var offlinePlaceholder: some View {
        VStack(spacing: 8) {
            Image(systemName: "wifi.slash")
                .font(.system(size: 26, weight: .regular))
                .foregroundStyle(.secondary)

            Text("Map preview requires an internet connection")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.primary)
                .multilineTextAlignment(.center)

            Text("Coordinate entry & QR generation still work offline")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(placeholderBackground)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Map preview requires an internet connection. Coordinate entry and QR generation still work offline.")
    }

    // MARK: - Actions

    /// Formats a coordinate value with 6 decimal places locked to POSIX ASCII digits and dot separator.
    nonisolated static func formatCoordinate(_ value: Double) -> String {
        String(format: "%.6f", locale: Locale(identifier: "en_US_POSIX"), value)
    }

    /// Writes tapped map coordinates back to the form fields at 6 decimal places atomically.
    private func placePin(at tapped: CLLocationCoordinate2D) {
        let latitude = min(max(tapped.latitude, -90), 90)
        var longitude = tapped.longitude.truncatingRemainder(dividingBy: 360)
        if longitude > 180 {
            longitude -= 360
        } else if longitude < -180 {
            longitude += 360
        }

        let latitudeText = Self.formatCoordinate(latitude)
        let longitudeText = Self.formatCoordinate(longitude)
        let didChangeCoordinate: Bool
        if let existing = coordinate {
            didChangeCoordinate = abs(existing.latitude - latitude) > 1e-6
                || abs(existing.longitude - longitude) > 1e-6
        } else {
            didChangeCoordinate = true
        }

        mapTapNonce &+= 1
        let wasSuppressing = viewModel.isSuppressingGeneration
        viewModel.isSuppressingGeneration = true
        viewModel.locationLatitude = latitudeText
        viewModel.locationLongitude = longitudeText
        if didChangeCoordinate {
            viewModel.locationLabel = ""
        }
        viewModel.isSuppressingGeneration = wasSuppressing
        if !wasSuppressing {
            viewModel.generateQRCode()
        }
    }

    private func requestMyLocation() {
        guard !isLocating else { return }
        isLocating = true
        statusMessage = nil

        locationHelper.requestCurrentLocation { outcome in
            isLocating = false
            switch outcome {
            case .located(let latitude, let longitude):
                viewModel.applyCurrentLocation(latitude: latitude, longitude: longitude)
                viewModel.locationMapFocusNonce &+= 1
            case .denied:
                showStatusMessage("Location access is off. Allow PocketKit in System Settings › Privacy & Security › Location Services, or enter coordinates manually.")
            case .unavailable:
                showStatusMessage("Couldn’t determine your location. Enter coordinates manually.")
            case .timedOut(let message):
                showStatusMessage(message)
            }
        }
    }

    private func showStatusMessage(_ message: String) {
        messageDismissTask?.cancel()
        statusMessage = message
        messageDismissTask = Task {
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { return }
            statusMessage = nil
        }
    }
}

// MARK: - Synchronous-Resize MKMapView Host

/// AppKit host view that keeps `MKMapView` locked synchronously to its rounded
/// CoreAnimation layer bounds during live resize and native full-screen zoom/unzoom.
@MainActor
private final class QRLocationMapHostView: NSView {
    let mapView: MKMapView
    var onDidMoveToWindow: (() -> Void)?

    override init(frame frameRect: NSRect) {
        self.mapView = MKMapView(frame: NSRect(origin: .zero, size: frameRect.size))
        super.init(frame: frameRect)

        wantsLayer = true
        layerContentsRedrawPolicy = .duringViewResize
        configureLayerMask()

        mapView.translatesAutoresizingMaskIntoConstraints = true
        mapView.autoresizingMask = [.width, .height]
        mapView.wantsLayer = true
        mapView.layerContentsRedrawPolicy = .duringViewResize
        mapView.preferredConfiguration = MKStandardMapConfiguration()
        mapView.isScrollEnabled = true
        mapView.isZoomEnabled = true
        mapView.isRotateEnabled = false
        mapView.isPitchEnabled = false
        mapView.showsCompass = false
        mapView.showsZoomControls = false
        mapView.showsScale = false

        addSubview(mapView)
        applyAdaptiveCanvasBackground()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil {
            onDidMoveToWindow?()
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyAdaptiveCanvasBackground()
    }

    override func setFrameSize(_ newSize: NSSize) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        super.setFrameSize(newSize)
        mapView.frame = bounds
        CATransaction.commit()
    }

    override func layout() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        super.layout()
        configureLayerMask()
        mapView.frame = bounds
        CATransaction.commit()
    }

    private func configureLayerMask() {
        layer?.cornerRadius = 8
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
    }

    private func applyAdaptiveCanvasBackground() {
        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let canvasColor = isDark
            ? NSColor(srgbRed: 0.14, green: 0.16, blue: 0.19, alpha: 1.0).cgColor
            : NSColor(srgbRed: 0.93, green: 0.92, blue: 0.89, alpha: 1.0).cgColor
        layer?.backgroundColor = canvasColor
        mapView.layer?.backgroundColor = canvasColor
    }
}

private struct QRLocationMKMapView: NSViewRepresentable {
    let coordinate: QRLocationMapPreview.QRMapCoordinate?
    let markerTitle: String
    let forceLocalZoomNonce: Int
    let mapTapNonce: Int
    let localZoomMeters: CLLocationDistance
    let closeZoomLatitudeDeltaThreshold: CLLocationDegrees
    let onTapCoordinate: (CLLocationCoordinate2D) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(
            localZoomMeters: localZoomMeters,
            closeZoomLatitudeDeltaThreshold: closeZoomLatitudeDeltaThreshold,
            onTapCoordinate: onTapCoordinate
        )
    }

    func makeNSView(context: Context) -> QRLocationMapHostView {
        let hostView = QRLocationMapHostView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
        let mapView = hostView.mapView
        mapView.delegate = context.coordinator

        let coordinator = context.coordinator
        hostView.onDidMoveToWindow = { [weak mapView, weak coordinator] in
            guard let mapView, let coordinator else { return }
            coordinator.applyPendingRegionIfNeeded(on: mapView)
        }

        let clickRecognizer = NSClickGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleMapClick(_:))
        )
        clickRecognizer.numberOfClicksRequired = 1
        clickRecognizer.delaysPrimaryMouseButtonEvents = false
        clickRecognizer.delegate = context.coordinator
        mapView.addGestureRecognizer(clickRecognizer)

        context.coordinator.sync(
            mapView: mapView,
            coordinate: coordinate,
            markerTitle: markerTitle,
            forceLocalZoomNonce: forceLocalZoomNonce,
            mapTapNonce: mapTapNonce
        )
        return hostView
    }

    func updateNSView(_ hostView: QRLocationMapHostView, context: Context) {
        context.coordinator.onTapCoordinate = onTapCoordinate
        context.coordinator.sync(
            mapView: hostView.mapView,
            coordinate: coordinate,
            markerTitle: markerTitle,
            forceLocalZoomNonce: forceLocalZoomNonce,
            mapTapNonce: mapTapNonce
        )
    }

    @MainActor
    final class Coordinator: NSObject, MKMapViewDelegate, NSGestureRecognizerDelegate {
        private static let markerReuseID = "QRLocationPinMarker"

        private let localZoomMeters: CLLocationDistance
        private let closeZoomLatitudeDeltaThreshold: CLLocationDegrees
        var onTapCoordinate: (CLLocationCoordinate2D) -> Void

        private var hasPerformedInitialSync = false
        private var lastSyncedCoordinate: QRLocationMapPreview.QRMapCoordinate?
        private var lastForceLocalZoomNonce: Int = 0
        private var lastMapTapNonce: Int = 0
        private var pendingWindowRegion: MKCoordinateRegion?
        private var currentAnnotation: MKPointAnnotation?
        nonisolated(unsafe) private var pendingSingleClickTask: Task<Void, Never>?

        init(
            localZoomMeters: CLLocationDistance,
            closeZoomLatitudeDeltaThreshold: CLLocationDegrees,
            onTapCoordinate: @escaping (CLLocationCoordinate2D) -> Void
        ) {
            self.localZoomMeters = localZoomMeters
            self.closeZoomLatitudeDeltaThreshold = closeZoomLatitudeDeltaThreshold
            self.onTapCoordinate = onTapCoordinate
        }

        deinit {
            pendingSingleClickTask?.cancel()
        }

        func sync(
            mapView: MKMapView,
            coordinate: QRLocationMapPreview.QRMapCoordinate?,
            markerTitle: String,
            forceLocalZoomNonce: Int,
            mapTapNonce: Int
        ) {
            let isInitialSync = !hasPerformedInitialSync
            hasPerformedInitialSync = true

            let previousCoordinate = lastSyncedCoordinate
            let didForceLocalZoom = !isInitialSync && forceLocalZoomNonce != lastForceLocalZoomNonce
            let didTapMap = !isInitialSync && mapTapNonce != lastMapTapNonce

            lastSyncedCoordinate = coordinate
            lastForceLocalZoomNonce = forceLocalZoomNonce
            lastMapTapNonce = mapTapNonce

            guard let coordinate else {
                pendingWindowRegion = nil
                if let existing = currentAnnotation {
                    mapView.removeAnnotation(existing)
                    currentAnnotation = nil
                }
                return
            }

            let clCoord = coordinate.clCoordinate
            guard CLLocationCoordinate2DIsValid(clCoord) else { return }

            // Update or create the single pin annotation.
            if let existing = currentAnnotation {
                if existing.coordinate.latitude != clCoord.latitude
                    || existing.coordinate.longitude != clCoord.longitude
                    || existing.title != markerTitle {
                    mapView.removeAnnotation(existing)
                    let replacement = MKPointAnnotation()
                    replacement.coordinate = clCoord
                    replacement.title = markerTitle
                    mapView.addAnnotation(replacement)
                    currentAnnotation = replacement
                }
            } else {
                let annotation = MKPointAnnotation()
                annotation.coordinate = clCoord
                annotation.title = markerTitle
                mapView.addAnnotation(annotation)
                currentAnnotation = annotation
            }

            let coordinateChanged = coordinate != previousCoordinate
            guard isInitialSync || coordinateChanged || didForceLocalZoom || didTapMap else {
                return
            }

            // Smart close-zoom preservation: if the user already manually zoomed in
            // to street/neighborhood level and clicks on the map to fine-tune the pin,
            // smoothly re-center on the new pin without zooming back out.
            if didTapMap, !didForceLocalZoom, !isInitialSync, previousCoordinate != nil {
                let currentSpan = mapView.region.span
                let isAlreadyCloseZoom = currentSpan.latitudeDelta.isFinite
                    && currentSpan.longitudeDelta.isFinite
                    && currentSpan.latitudeDelta > 0
                    && currentSpan.longitudeDelta > 0
                    && currentSpan.latitudeDelta <= closeZoomLatitudeDeltaThreshold

                if isAlreadyCloseZoom {
                    pendingWindowRegion = nil
                    mapView.setCenter(clCoord, animated: true)
                    return
                }
            }

            // Frame a crisp ~1,000m × 1,000m local neighborhood region centered on the pin.
            let region = localNeighborhoodRegion(for: clCoord)
            if mapView.window == nil {
                pendingWindowRegion = region
                mapView.setRegion(region, animated: false)
            } else {
                pendingWindowRegion = nil
                mapView.setRegion(region, animated: !isInitialSync)
            }
        }

        func applyPendingRegionIfNeeded(on mapView: MKMapView) {
            guard mapView.window != nil, let region = pendingWindowRegion else { return }
            pendingWindowRegion = nil
            mapView.setRegion(region, animated: false)
        }

        private func localNeighborhoodRegion(for coordinate: CLLocationCoordinate2D) -> MKCoordinateRegion {
            let region = MKCoordinateRegion(
                center: coordinate,
                latitudinalMeters: localZoomMeters,
                longitudinalMeters: localZoomMeters
            )
            let latDelta = region.span.latitudeDelta
            let lonDelta = region.span.longitudeDelta
            if latDelta.isFinite, lonDelta.isFinite, latDelta > 0, lonDelta > 0 {
                return MKCoordinateRegion(
                    center: coordinate,
                    span: MKCoordinateSpan(
                        latitudeDelta: min(latDelta, 180),
                        longitudeDelta: min(lonDelta, 360)
                    )
                )
            }
            return MKCoordinateRegion(
                center: coordinate,
                span: MKCoordinateSpan(latitudeDelta: 0.009, longitudeDelta: 0.009)
            )
        }

        @objc func handleMapClick(_ recognizer: NSClickGestureRecognizer) {
            guard recognizer.state == .ended,
                  let mapView = recognizer.view as? MKMapView else {
                return
            }

            let clickCount = NSApp.currentEvent?.clickCount ?? 1
            if clickCount >= 2 {
                pendingSingleClickTask?.cancel()
                pendingSingleClickTask = nil
                return
            }

            let point = recognizer.location(in: mapView)
            let tapped = mapView.convert(point, toCoordinateFrom: mapView)
            guard CLLocationCoordinate2DIsValid(tapped) else { return }

            pendingSingleClickTask?.cancel()
            let delaySeconds = min(max(NSEvent.doubleClickInterval, 0.18), 0.28)
            pendingSingleClickTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(delaySeconds))
                guard !Task.isCancelled, let self else { return }
                self.pendingSingleClickTask = nil
                self.onTapCoordinate(tapped)
            }
        }

        func gestureRecognizer(
            _ gestureRecognizer: NSGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: NSGestureRecognizer
        ) -> Bool {
            true
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: any MKAnnotation) -> MKAnnotationView? {
            guard annotation is MKPointAnnotation else { return nil }
            let view = (mapView.dequeueReusableAnnotationView(withIdentifier: Self.markerReuseID) as? MKMarkerAnnotationView)
                ?? MKMarkerAnnotationView(annotation: annotation, reuseIdentifier: Self.markerReuseID)
            view.annotation = annotation
            view.titleVisibility = .adaptive
            view.animatesWhenAdded = false
            return view
        }
    }
}
