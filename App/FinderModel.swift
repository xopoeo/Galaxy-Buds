import CoreLocation
import Foundation

/// 耳机最后一次被发现的位置。
struct SeenPlace: Codable, Equatable {
    var latitude: Double
    var longitude: Double
    var accuracy: Double
    var date: Date

    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }
}

/// 记录耳机最后出现的时间和位置。
/// 独立于蓝牙监视器，避免每条广播都刷新其他页面。
final class FinderModel: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var lastSeen: Date?
    @Published private(set) var place: SeenPlace?
    @Published private(set) var locationDenied = false
    /// 总开关：关闭后不再定位，“位置”页也会隐藏。
    @Published var recordLocation = UserDefaults.standard.object(forKey: "finderRecordLocation") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(recordLocation, forKey: "finderRecordLocation")
            if recordLocation { requestLocationIfAllowed() }
        }
    }

    var suspended = false {
        didSet { if suspended { pendingSighting = nil; manager.stopUpdatingLocation() } }
    }
    private let manager = CLLocationManager()
    private var lastSeenPublish = Date.distantPast
    private var lastLocationRequest = Date.distantPast
    private var pendingSighting: Date?

    private static let placeKey = "finderPlace"
    private static let seenKey = "finderLastSeen"

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        if let data = UserDefaults.standard.data(forKey: Self.placeKey) {
            place = try? JSONDecoder().decode(SeenPlace.self, from: data)
        }
        if let time = UserDefaults.standard.object(forKey: Self.seenKey) as? Double {
            lastSeen = Date(timeIntervalSince1970: time)
        }
        updateDenied()
    }

    /// 每收到一条耳机广播调用一次。
    func sighting() {
        guard recordLocation, !suspended else { return }
        let now = Date()
        if now.timeIntervalSince(lastSeenPublish) >= 5 {
            lastSeenPublish = now
            lastSeen = now
            UserDefaults.standard.set(now.timeIntervalSince1970, forKey: Self.seenKey)
        }
        if now.timeIntervalSince(lastLocationRequest) >= 60 {
            lastLocationRequest = now
            pendingSighting = now
            requestLocationIfAllowed()
        }
    }

    func clearPlace() {
        place = nil
        lastSeen = nil
        UserDefaults.standard.removeObject(forKey: Self.placeKey)
        UserDefaults.standard.removeObject(forKey: Self.seenKey)
    }

    // MARK: 定位

    private func requestLocationIfAllowed() {
        guard !suspended else { return }
        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways:
            manager.requestLocation()
        default:
            break
        }
        updateDenied()
    }

    private func updateDenied() {
        let status = manager.authorizationStatus
        locationDenied = status == .denied || status == .restricted
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        updateDenied()
        if pendingSighting != nil, manager.authorizationStatus == .authorizedWhenInUse || manager.authorizationStatus == .authorizedAlways {
            manager.requestLocation()
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        let seen = SeenPlace(latitude: location.coordinate.latitude, longitude: location.coordinate.longitude,
                             accuracy: max(location.horizontalAccuracy, 10), date: pendingSighting ?? Date())
        pendingSighting = nil
        place = seen
        if let data = try? JSONEncoder().encode(seen) {
            UserDefaults.standard.set(data, forKey: Self.placeKey)
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // 单次定位失败不影响使用，下一次发现耳机时会重试。
    }
}
