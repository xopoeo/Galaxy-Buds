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

/// 查找耳机：根据广播信号强度判断远近，并记录耳机最后出现的时间和位置。
/// 独立于蓝牙监视器，避免每条广播都刷新其他页面。
final class FinderModel: NSObject, ObservableObject, CLLocationManagerDelegate {
    enum Proximity: Int {
        case veryFar, far, near, veryNear

        var title: String {
            switch self {
            case .veryNear: return "很近"
            case .near: return "较近"
            case .far: return "较远"
            case .veryFar: return "很远"
            }
        }

        /// 0...4 格信号。
        var bars: Int { rawValue + 1 }

        init(rssi: Int) {
            if rssi >= -55 { self = .veryNear }
            else if rssi >= -70 { self = .near }
            else if rssi >= -85 { self = .far }
            else { self = .veryFar }
        }
    }

    @Published private(set) var finding = false
    /// 平滑后的信号强度（dBm）。
    @Published private(set) var signal: Int?
    @Published private(set) var signalDate: Date?
    @Published private(set) var lastSeen: Date?
    @Published private(set) var place: SeenPlace?
    @Published private(set) var locationDenied = false
    @Published var recordLocation = UserDefaults.standard.object(forKey: "finderRecordLocation") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(recordLocation, forKey: "finderRecordLocation")
            if recordLocation { requestLocationIfAllowed() }
        }
    }

    private let manager = CLLocationManager()
    private var smoothed: Double?
    private var lastSignalPublish = Date.distantPast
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

    func setFinding(_ value: Bool) {
        guard finding != value else { return }
        finding = value
        smoothed = nil
        if !value { signal = nil }
    }

    /// 每收到一条耳机广播调用一次。
    func sighting(rssi: Int?) {
        let now = Date()
        if let rssi {
            smoothed = smoothed.map { $0 * 0.7 + Double(rssi) * 0.3 } ?? Double(rssi)
        }
        if finding, now.timeIntervalSince(lastSignalPublish) >= 0.5 {
            lastSignalPublish = now
            signal = smoothed.map { Int($0.rounded()) }
            signalDate = now
        }
        if now.timeIntervalSince(lastSeenPublish) >= 5 {
            lastSeenPublish = now
            lastSeen = now
            UserDefaults.standard.set(now.timeIntervalSince1970, forKey: Self.seenKey)
        }
        if recordLocation, now.timeIntervalSince(lastLocationRequest) >= 60 {
            lastLocationRequest = now
            pendingSighting = now
            requestLocationIfAllowed()
        }
    }

    func clearPlace() {
        place = nil
        UserDefaults.standard.removeObject(forKey: Self.placeKey)
    }

    // MARK: 定位

    private func requestLocationIfAllowed() {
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
