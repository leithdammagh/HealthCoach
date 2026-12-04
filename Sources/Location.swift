import Foundation
import CoreLocation

struct RoutePoint: Codable {
    var t: Double
    var lat: Double
    var lon: Double
}

/// Optional GPS route recording from the iPhone (the bracelet has no GPS).
/// Nothing is recorded unless tracking is started, and routes stay on the phone.
final class LocationTracker: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let shared = LocationTracker()

    @Published var tracking = false
    @Published var points: [RoutePoint] = []
    @Published var denied = false

    private let manager = CLLocationManager()

    private var fileURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("routes.json")
    }

    private override init() {
        super.init()
        manager.delegate = self
        if let data = try? Data(contentsOf: fileURL),
           let saved = try? JSONDecoder().decode([RoutePoint].self, from: data) {
            let cutoff = Date().addingDays(-60).timeIntervalSince1970
            points = saved.filter { $0.t > cutoff }
        }
    }

    func start() {
        manager.requestWhenInUseAuthorization()
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = 8
        manager.activityType = .fitness
        manager.pausesLocationUpdatesAutomatically = false
        manager.allowsBackgroundLocationUpdates = true
        manager.showsBackgroundLocationIndicator = true
        manager.startUpdatingLocation()
        tracking = true
    }

    func stop() {
        manager.stopUpdatingLocation()
        tracking = false
        save()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(points) { try? data.write(to: fileURL, options: .atomic) }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        denied = manager.authorizationStatus == .denied || manager.authorizationStatus == .restricted
        if denied { tracking = false }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        for l in locations where l.horizontalAccuracy >= 0 && l.horizontalAccuracy <= 30 {
            points.append(RoutePoint(t: l.timestamp.timeIntervalSince1970, lat: l.coordinate.latitude, lon: l.coordinate.longitude))
        }
        if points.count % 20 == 0 { save() }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}

    /// Recorded stretches for a day; a gap of over 2 minutes starts a new stretch.
    func segments(on day: Date) -> [[CLLocationCoordinate2D]] {
        let lo = day.dayStart.timeIntervalSince1970, hi = lo + 86400
        var out: [[CLLocationCoordinate2D]] = []
        var lastT = 0.0
        for p in points where p.t >= lo && p.t < hi {
            let c = CLLocationCoordinate2D(latitude: p.lat, longitude: p.lon)
            if out.isEmpty || p.t - lastT > 120 { out.append([c]) } else { out[out.count - 1].append(c) }
            lastT = p.t
        }
        return out
    }

    /// GPS distance in metres along the recorded stretches.
    func distanceM(on day: Date) -> Double {
        var total = 0.0
        for seg in segments(on: day) where seg.count > 1 {
            for i in 1..<seg.count {
                let a = CLLocation(latitude: seg[i - 1].latitude, longitude: seg[i - 1].longitude)
                let b = CLLocation(latitude: seg[i].latitude, longitude: seg[i].longitude)
                total += b.distance(from: a)
            }
        }
        return total
    }
}
