import CoreLocation
import Observation

/// Keeps the app awake after it is closed, so it can look at the roster every few minutes.
/// iOS has one general way to stay awake: location updates. The position itself is ignored: not read, not saved, not sent.
@MainActor @Observable final class LiveWatch: NSObject, CLLocationManagerDelegate {
    private(set) var running = false
    private(set) var denied = false
    @ObservationIgnored private let manager = CLLocationManager()
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var wanted = false
    @ObservationIgnored private var minutes = 5
    @ObservationIgnored var look: () async -> Void = {}

    override init() {
        super.init()
        manager.delegate = self
        // Since iOS 16.4 an app with a coarser setting or a distance filter is put to sleep anyway.
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        manager.distanceFilter = kCLDistanceFilterNone
        manager.pausesLocationUpdatesAutomatically = false
        manager.showsBackgroundLocationIndicator = true
    }

    /// Only works while the app is on screen: iOS does not let a closed app start this by itself.
    func start(every minutes: Int) {
        let same = running && self.minutes == minutes
        self.minutes = minutes
        wanted = true
        if same { return }
        switch manager.authorizationStatus {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .authorizedAlways, .authorizedWhenInUse: run()
        default: denied = true
        }
    }

    func stop() {
        wanted = false
        denied = false
        halt()
        Alerts.watchEnded()
    }

    private func run() {
        denied = false
        manager.allowsBackgroundLocationUpdates = true
        manager.startUpdatingLocation()
        running = true
        loop?.cancel()
        loop = Task { [minutes] in
            while !Task.isCancelled {
                // Twenty minutes at least, so one slow look is not a false alarm.
                Alerts.expectNextLook(within: max(20, minutes * 3))
                await look()
                try? await Task.sleep(for: .seconds(minutes * 60))
            }
        }
    }

    private func halt() {
        loop?.cancel()
        loop = nil
        running = false
        manager.stopUpdatingLocation()
        manager.allowsBackgroundLocationUpdates = false
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            guard wanted else { return }
            switch self.manager.authorizationStatus {
            case .notDetermined: break
            case .authorizedAlways, .authorizedWhenInUse: if !running { run() }
            default:
                halt()
                denied = true
                Alerts.watchEnded()
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {}
    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
}
