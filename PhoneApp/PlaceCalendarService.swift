import CoreLocation
import EventKit
import Foundation

@MainActor
final class PlaceCalendarService: NSObject, CLLocationManagerDelegate {
    private let locationManager = CLLocationManager()
    private let eventStore = EKEventStore()
    var onPlace: ((PlaceSample) -> Void)?

    override init() {
        super.init()
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    var locationStatusText: String {
        switch locationManager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            return "已允许使用时访问"
        case .denied, .restricted:
            return "未允许，需到系统设置打开"
        default:
            return "尚未授权"
        }
    }

    var calendarStatusText: String {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess, .authorized:
            return "已允许读取"
        case .denied, .restricted:
            return "未允许，需到系统设置打开"
        default:
            return "尚未授权"
        }
    }

    func requestLocation() {
        locationManager.requestWhenInUseAuthorization()
    }

    func requestCalendar() async {
        _ = try? await eventStore.requestFullAccessToEvents()
    }

    func capturePlaceIfAllowed() {
        let status = locationManager.authorizationStatus
        guard status == .authorizedWhenInUse || status == .authorizedAlways else { return }
        locationManager.requestLocation()
    }

    func todayCalendarSummary() -> String {
        let status = EKEventStore.authorizationStatus(for: .event)
        guard status == .fullAccess || status == .authorized else { return "" }
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: Date())
        guard let end = calendar.date(byAdding: .day, value: 1, to: start) else { return "" }
        let predicate = eventStore.predicateForEvents(withStart: start, end: end, calendars: nil)
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return eventStore.events(matching: predicate)
            .sorted { $0.startDate < $1.startDate }
            .map { "\(formatter.string(from: $0.startDate)) \($0.title ?? "未命名日程")" }
            .joined(separator: "\n")
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        let sample = PlaceSample(
            id: UUID(),
            recordedAt: Date(),
            latitude: location.coordinate.latitude,
            longitude: location.coordinate.longitude,
            label: ""
        )
        Task { @MainActor in
            self.onPlace?(sample)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
}
