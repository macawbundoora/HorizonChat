import Combine
import CoreLocation
import Foundation

final class CompassManager: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var latitude: Double?
    @Published private(set) var longitude: Double?
    @Published private(set) var peerName: String = ""
    @Published private(set) var distanceMeters: Double?
    @Published private(set) var relativeBearing: Double = 0
    @Published private(set) var authorizationDenied = false

    private let manager = CLLocationManager()
    private var magneticHeading: Double?
    private var peerLatitude: Double?
    private var peerLongitude: Double?
    private var didStart = false

    var distanceText: String {
        if authorizationDenied {
            return "Location off"
        }
        guard peerLatitude != nil else {
            return "No peer location"
        }
        guard let distanceMeters else {
            return "Locating…"
        }
        if distanceMeters < 1000 {
            return "\(Int(distanceMeters.rounded())) m"
        }
        return String(format: "%.1f km", distanceMeters / 1000)
    }

    func start() {
        guard !didStart else { return }
        didStart = true
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.headingFilter = 2
        manager.requestWhenInUseAuthorization()
        manager.startUpdatingLocation()
        if CLLocationManager.headingAvailable() {
            manager.startUpdatingHeading()
        }
    }

    func track(name: String, latitude: Double, longitude: Double) {
        peerName = name
        peerLatitude = latitude
        peerLongitude = longitude
        recompute()
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            switch manager.authorizationStatus {
            case .authorizedAlways, .authorizedWhenInUse:
                self.authorizationDenied = false
                manager.startUpdatingLocation()
                if CLLocationManager.headingAvailable() {
                    manager.startUpdatingHeading()
                }
            case .denied, .restricted:
                self.authorizationDenied = true
                self.distanceMeters = nil
            default:
                break
            }
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        DispatchQueue.main.async { [weak self] in
            self?.latitude = location.coordinate.latitude
            self?.longitude = location.coordinate.longitude
            self?.recompute()
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
        guard newHeading.headingAccuracy >= 0 else { return }
        DispatchQueue.main.async { [weak self] in
            self?.magneticHeading = newHeading.magneticHeading
            self?.recompute()
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if self.manager.authorizationStatus == .denied || self.manager.authorizationStatus == .restricted {
                self.authorizationDenied = true
            }
        }
    }

    private func recompute() {
        guard let latitude, let longitude, let peerLatitude, let peerLongitude else {
            distanceMeters = nil
            return
        }
        let here = CLLocation(latitude: latitude, longitude: longitude)
        let there = CLLocation(latitude: peerLatitude, longitude: peerLongitude)
        distanceMeters = here.distance(from: there)

        let absolute = Self.bearing(
            fromLatitude: latitude,
            fromLongitude: longitude,
            toLatitude: peerLatitude,
            toLongitude: peerLongitude
        )
        if let magneticHeading, magneticHeading >= 0 {
            relativeBearing = (absolute - magneticHeading + 360).truncatingRemainder(dividingBy: 360)
        } else {
            relativeBearing = absolute
        }
    }

    private static func bearing(
        fromLatitude: Double,
        fromLongitude: Double,
        toLatitude: Double,
        toLongitude: Double
    ) -> Double {
        let lat1 = fromLatitude * .pi / 180
        let lat2 = toLatitude * .pi / 180
        let deltaLongitude = (toLongitude - fromLongitude) * .pi / 180
        let y = sin(deltaLongitude) * cos(lat2)
        let x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(deltaLongitude)
        let degrees = atan2(y, x) * 180 / .pi
        return (degrees + 360).truncatingRemainder(dividingBy: 360)
    }
}
