//
//  QRLocationSupport.swift
//  PocketKit
//
//  Lightweight, Swift 6 concurrency-safe helpers for the Location QR template map:
//  - `QRNetworkReachability` (NWPathMonitor) decides online map vs. offline placeholder.
//  - `QRLocationRequestHelper` (CLLocationManager) fills coordinates from the current
//    location ONLY after the user taps `My Location` (never prompts on launch).
//

import Foundation
import CoreLocation
import Network
import Observation

// MARK: - Network Reachability

@MainActor
@Observable
final class QRNetworkReachability {
    /// Optimistic default avoids flashing the offline placeholder while the first
    /// path update is delivered (typically within a few milliseconds).
    private(set) var isOnline: Bool = true

    @ObservationIgnored private var monitor: NWPathMonitor?

    func start() {
        guard monitor == nil else { return }

        let newMonitor = NWPathMonitor()
        newMonitor.pathUpdateHandler = { [weak self] path in
            let online = path.status == .satisfied
            Task { @MainActor [weak self] in
                self?.isOnline = online
            }
        }
        newMonitor.start(queue: DispatchQueue(label: "com.pocketkit.qr.location.reachability"))
        monitor = newMonitor
    }

    func stop() {
        monitor?.cancel()
        monitor = nil
    }
}

// MARK: - On-Demand Current Location

@MainActor
final class QRLocationRequestHelper: NSObject, CLLocationManagerDelegate {
    enum Outcome {
        case located(latitude: Double, longitude: Double)
        case denied
        case unavailable
    }

    // The manager is created lazily on the first `My Location` tap so that merely
    // opening the Location template never touches Core Location.
    private var manager: CLLocationManager?
    private var completion: (@MainActor (Outcome) -> Void)?
    private var isAwaitingAuthorization = false

    var isRequestInFlight: Bool { completion != nil }

    func requestCurrentLocation(completion: @escaping @MainActor (Outcome) -> Void) {
        guard self.completion == nil else { return }
        self.completion = completion

        let activeManager: CLLocationManager
        if let existing = manager {
            activeManager = existing
        } else {
            let created = CLLocationManager()
            created.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
            created.delegate = self
            manager = created
            activeManager = created
        }

        switch activeManager.authorizationStatus {
        case .notDetermined:
            isAwaitingAuthorization = true
            activeManager.requestWhenInUseAuthorization()
        case .denied, .restricted:
            finish(.denied)
        default:
            activeManager.requestLocation()
        }
    }

    private func finish(_ outcome: Outcome) {
        let pending = completion
        completion = nil
        isAwaitingAuthorization = false
        pending?(outcome)
    }

    private func handleAuthorizationChange(_ status: CLAuthorizationStatus) {
        // Ignore the initial delegate callback and any change not triggered by a tap.
        guard isAwaitingAuthorization else { return }

        switch status {
        case .notDetermined:
            return
        case .denied, .restricted:
            finish(.denied)
        default:
            isAwaitingAuthorization = false
            manager?.requestLocation()
        }
    }

    private func handleLocation(latitude: Double, longitude: Double) {
        finish(.located(latitude: latitude, longitude: longitude))
    }

    private func handleFailure(isDenied: Bool) {
        finish(isDenied ? .denied : .unavailable)
    }

    // MARK: CLLocationManagerDelegate

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor [weak self] in
            self?.handleAuthorizationChange(status)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let latest = locations.last else { return }
        let latitude = latest.coordinate.latitude
        let longitude = latest.coordinate.longitude
        Task { @MainActor [weak self] in
            self?.handleLocation(latitude: latitude, longitude: longitude)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        let isDenied = (error as? CLError)?.code == .denied
        Task { @MainActor [weak self] in
            self?.handleFailure(isDenied: isDenied)
        }
    }
}
