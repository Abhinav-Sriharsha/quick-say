import CoreLocation
import Foundation

/// Notices when you arrive home, using iOS region monitoring.
/// iOS wakes QuickSay in the background when you cross into the area, even if the app was closed.
@MainActor
final class HomeWatcher: NSObject, ObservableObject {
    static let shared = HomeWatcher()

    @Published private(set) var status = ""

    private let manager = CLLocationManager()
    private let regionID = "home"
    private var located: CheckedContinuation<CLLocation?, Never>?
    private var lastWelcome = Date.distantPast

    private override init() {
        super.init()
        manager.delegate = self
    }

    var hasHome: Bool { Store.shared.settings.homeLatitude != nil }

    /// Call at every launch, so arrivals are noticed after iOS relaunches the app.
    func resume() {
        guard let lat = Store.shared.settings.homeLatitude, let lon = Store.shared.settings.homeLongitude else { return }
        watch(CLLocationCoordinate2D(latitude: lat, longitude: lon))
    }

    /// Saves where you are now as home.
    func setHomeHere() async {
        status = "Finding you…"
        manager.requestWhenInUseAuthorization()
        manager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
        let location = await withCheckedContinuation { done in
            located = done
            // If permission hasn't been answered yet, the request goes out once it is (see below).
            if authorized { manager.requestLocation() }
        }
        guard let location else {
            status = "Couldn't get your location. Check Location in Settings."
            return
        }
        Store.shared.settings.homeLatitude = location.coordinate.latitude
        Store.shared.settings.homeLongitude = location.coordinate.longitude
        // Arrivals need "Always": iOS asks for this as a second step.
        manager.requestAlwaysAuthorization()
        watch(location.coordinate)
        status = "Home saved."
    }

    func clearHome() {
        manager.monitoredRegions.forEach { manager.stopMonitoring(for: $0) }
        Store.shared.settings.homeLatitude = nil
        Store.shared.settings.homeLongitude = nil
        status = ""
    }

    private func watch(_ center: CLLocationCoordinate2D) {
        guard CLLocationManager.isMonitoringAvailable(for: CLCircularRegion.self) else { return }
        manager.monitoredRegions.filter { $0.identifier == regionID }.forEach { manager.stopMonitoring(for: $0) }
        let region = CLCircularRegion(center: center, radius: 150, identifier: regionID)
        region.notifyOnEntry = true
        region.notifyOnExit = false
        manager.startMonitoring(for: region)
    }

    fileprivate func arrived() {
        // Region edges can fire twice when you walk in and out of range.
        guard Date().timeIntervalSince(lastWelcome) > 30 * 60 else { return }
        lastWelcome = Date()
        Moments.welcomeHome()
    }

    private var authorized: Bool {
        [.authorizedWhenInUse, .authorizedAlways].contains(manager.authorizationStatus)
    }

    fileprivate func permissionChanged() {
        guard located != nil else { return }
        if authorized {
            manager.requestLocation()
        } else if manager.authorizationStatus != .notDetermined {
            found(nil)
        }
    }

    fileprivate func found(_ location: CLLocation?) {
        located?.resume(returning: location)
        located = nil
    }
}

extension HomeWatcher: CLLocationManagerDelegate {
    nonisolated func locationManager(_ manager: CLLocationManager, didEnterRegion region: CLRegion) {
        guard region.identifier == "home" else { return }
        Task { @MainActor in HomeWatcher.shared.arrived() }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let last = locations.last
        Task { @MainActor in HomeWatcher.shared.found(last) }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in HomeWatcher.shared.permissionChanged() }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in HomeWatcher.shared.found(nil) }
    }
}
