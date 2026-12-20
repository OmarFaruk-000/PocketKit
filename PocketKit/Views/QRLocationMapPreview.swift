//
//  QRLocationMapPreview.swift
//  PocketKit
//
//  Interactive Apple Maps preview embedded in the Location QR template.
//  Online: native SwiftUI `Map` bi-directionally synced with latitude/longitude
//  (tap to place the pin; `My Location` fills from Core Location on demand only).
//  Offline: calm full-height placeholder — coordinate entry and QR generation
//  never depend on the network.
//

import SwiftUI
import MapKit

struct QRLocationMapPreview: View {
    @Bindable var viewModel: QRCodeViewModel

    @State private var reachability = QRNetworkReachability()
    @State private var locationHelper = QRLocationRequestHelper()
    @State private var cameraPosition: MapCameraPosition = .automatic
    @State private var visibleSpan = Self.defaultSpan
    @State private var lastPlacedCoordinate: QRMapCoordinate?
    @State private var isLocating = false
    @State private var statusMessage: String?
    @State private var messageDismissTask: Task<Void, Never>?

    @Environment(\.colorScheme) private var colorScheme

    private static let defaultSpan = MKCoordinateSpan(latitudeDelta: 0.05, longitudeDelta: 0.05)

    /// Validated map coordinate derived from the latitude/longitude text fields.
    private struct QRMapCoordinate: Equatable {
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
            }
        }
        .frame(maxWidth: .infinity, minHeight: 160, maxHeight: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(hairlineBorder, lineWidth: 1)
        )
        .onAppear {
            reachability.start()
            if let coordinate {
                recenterCamera(on: coordinate, span: Self.defaultSpan)
            }
        }
        .onDisappear {
            reachability.stop()
            messageDismissTask?.cancel()
            messageDismissTask = nil
        }
        .onChange(of: coordinate) { oldValue, newValue in
            guard let newValue else { return }
            // Pins placed by tapping the map must not yank the camera away from the click.
            if newValue == lastPlacedCoordinate { return }
            recenterCamera(on: newValue, span: oldValue == nil ? Self.defaultSpan : visibleSpan)
        }
    }

    // MARK: - Online Map

    private var mapContent: some View {
        MapReader { proxy in
            Map(position: $cameraPosition, interactionModes: [.pan, .zoom]) {
                if let coordinate {
                    Marker(markerTitle, coordinate: coordinate.clCoordinate)
                }
            }
            .mapStyle(.standard)
            .onMapCameraChange(frequency: .onEnd) { context in
                visibleSpan = context.region.span
            }
            .gesture(
                SpatialTapGesture(coordinateSpace: .local)
                    .onEnded { value in
                        guard let tapped = proxy.convert(value.location, from: .local) else { return }
                        placePin(at: tapped)
                    }
            )
        }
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

    private func recenterCamera(on target: QRMapCoordinate, span: MKCoordinateSpan) {
        cameraPosition = .region(MKCoordinateRegion(center: target.clCoordinate, span: span))
    }

    /// Writes tapped map coordinates back to the form fields at 6 decimal places.
    private func placePin(at tapped: CLLocationCoordinate2D) {
        let latitude = min(max(tapped.latitude, -90), 90)
        var longitude = tapped.longitude.truncatingRemainder(dividingBy: 360)
        if longitude > 180 {
            longitude -= 360
        } else if longitude < -180 {
            longitude += 360
        }

        let latitudeText = String(format: "%.6f", latitude)
        let longitudeText = String(format: "%.6f", longitude)

        if let parsedLat = QRCodeService.parseLatitude(latitudeText),
           let parsedLon = QRCodeService.parseLongitude(longitudeText) {
            lastPlacedCoordinate = QRMapCoordinate(latitude: parsedLat.value, longitude: parsedLon.value)
        }

        viewModel.locationLatitude = latitudeText
        viewModel.locationLongitude = longitudeText
    }

    private func requestMyLocation() {
        guard !isLocating else { return }
        isLocating = true
        statusMessage = nil

        locationHelper.requestCurrentLocation { outcome in
            isLocating = false
            switch outcome {
            case .located(let latitude, let longitude):
                // Clear the tap marker so the camera follows the located coordinate.
                lastPlacedCoordinate = nil
                viewModel.locationLatitude = String(format: "%.6f", latitude)
                viewModel.locationLongitude = String(format: "%.6f", longitude)
            case .denied:
                showStatusMessage("Location access is off. Allow PocketKit in System Settings › Privacy & Security › Location Services, or enter coordinates manually.")
            case .unavailable:
                showStatusMessage("Couldn’t determine your location. Enter coordinates manually.")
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
