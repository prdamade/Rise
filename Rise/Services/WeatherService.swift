import Foundation
import CoreLocation

struct WeatherNow: Equatable {
    var temperature: Double
    var high: Double
    var low: Double
    var code: Int
    var fahrenheit: Bool

    var unit: String { fahrenheit ? "°F" : "°C" }

    var symbol: String {
        switch code {
        case 0: return "sun.max.fill"
        case 1, 2: return "cloud.sun.fill"
        case 3: return "cloud.fill"
        case 45, 48: return "cloud.fog.fill"
        case 51...57: return "cloud.drizzle.fill"
        case 61...67, 80...82: return "cloud.rain.fill"
        case 71...77, 85, 86: return "cloud.snow.fill"
        case 95...99: return "cloud.bolt.rain.fill"
        default: return "cloud.sun.fill"
        }
    }

    var summary: String {
        switch code {
        case 0: return "Clear"
        case 1, 2: return "Partly cloudy"
        case 3: return "Cloudy"
        case 45, 48: return "Foggy"
        case 51...57: return "Drizzle"
        case 61...67, 80...82: return "Rain"
        case 71...77, 85, 86: return "Snow"
        case 95...99: return "Storms"
        default: return "Mixed"
        }
    }
}

/// Free weather from Open-Meteo (no account or API key). Only runs if the user turns weather on.
@MainActor
final class WeatherService: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let shared = WeatherService()

    @Published private(set) var current: WeatherNow?
    @Published private(set) var status: String?

    private let manager = CLLocationManager()
    private var lastFetch: Date?

    private var request: Task<Void, Never>?
    private var enabled: Bool { UserDefaults.standard.bool(forKey: Keys.showWeather) }
    private var allowed: Bool {
        enabled && (manager.authorizationStatus == .authorizedWhenInUse || manager.authorizationStatus == .authorizedAlways)
    }

    func reset() {
        request?.cancel()
        request = nil
        manager.stopUpdatingLocation()
        current = nil
        lastFetch = nil
        status = nil
    }

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyThreeKilometers
    }

    func refresh(force: Bool = false) {
        guard enabled else { reset(); return }
        if !force, let l = lastFetch, Date().timeIntervalSince(l) < 30 * 60, current != nil { return }
        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .denied, .restricted:
            reset()
            status = "Location is off for Wake."
        default:
            manager.requestLocation()
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            guard self.allowed else { self.reset(); return }
            self.refresh()
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last, loc.horizontalAccuracy >= 0, CLLocationCoordinate2DIsValid(loc.coordinate) else { return }
        let lat = loc.coordinate.latitude, lon = loc.coordinate.longitude
        Task { @MainActor in
            guard self.allowed else { return }
            self.request?.cancel()
            self.request = Task { await self.fetch(lat: lat, lon: lon) }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in if self.allowed { self.status = "Couldn't get location." } }
    }

    private func fetch(lat: Double, lon: Double) async {
        guard allowed, !Task.isCancelled else { return }
        let f = UserDefaults.standard.object(forKey: Keys.fahrenheit) as? Bool
            ?? (Locale.current.measurementSystem == .us)
        var c = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        c.queryItems = [
            .init(name: "latitude", value: String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), lat)),
            .init(name: "longitude", value: String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), lon)),
            .init(name: "current", value: "temperature_2m,weather_code"),
            .init(name: "daily", value: "temperature_2m_max,temperature_2m_min"),
            .init(name: "forecast_days", value: "1"),
            .init(name: "timezone", value: "auto"),
            .init(name: "temperature_unit", value: f ? "fahrenheit" : "celsius"),
        ]
        guard let url = c.url else { return }
        do {
            let config = URLSessionConfiguration.ephemeral
            config.urlCache = nil
            config.httpCookieStorage = nil
            let session = URLSession(configuration: config)
            defer { session.invalidateAndCancel() }
            let (data, _) = try await session.data(from: url)
            guard allowed, !Task.isCancelled else { return }
            struct Resp: Decodable {
                struct Cur: Decodable { let temperature_2m: Double; let weather_code: Int }
                struct Daily: Decodable { let temperature_2m_max: [Double]; let temperature_2m_min: [Double] }
                let current: Cur
                let daily: Daily
            }
            let r = try JSONDecoder().decode(Resp.self, from: data)
            current = WeatherNow(temperature: r.current.temperature_2m,
                                 high: r.daily.temperature_2m_max.first ?? r.current.temperature_2m,
                                 low: r.daily.temperature_2m_min.first ?? r.current.temperature_2m,
                                 code: r.current.weather_code, fahrenheit: f)
            lastFetch = Date()
            status = nil
        } catch {
            guard allowed, !Task.isCancelled else { return }
            status = "Weather unavailable."
        }
    }
}
