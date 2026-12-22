// Open-Meteo's two addresses, for the Weather widget (docs/widgets/weather.md). Free without a key. It is sent the name
// being looked for, or a place's rounded coordinates, and nothing else of the person's.

import BarModel
import Foundation

public enum WeatherReader {
    public struct Failure: Error {
        /// No way to the internet, not the service's trouble.
        public var offline: Bool
    }

    /// No cookies, nothing kept on disk, and nothing that waits for long.
    private static let session: URLSession = {
        let setup = URLSessionConfiguration.ephemeral
        (setup.timeoutIntervalForRequest, setup.timeoutIntervalForResource) = (15, 15)
        // Or macOS names the person's languages and the app's version.
        setup.httpAdditionalHeaders = ["User-Agent": "Meniscus", "Accept-Language": "en"]
        setup.httpCookieStorage = nil
        setup.urlCache = nil
        return URLSession(configuration: setup)
    }()

    /// The matches for a city's name.
    public static func search(_ name: String) async throws -> [WeatherPlace] {
        let data = try await get("https://geocoding-api.open-meteo.com/v1/search",
                                 ["name": String(name.prefix(80)), "count": "5", "language": "en", "format": "json"])
        guard let found = WeatherPlace.matches(from: data) else { throw Failure(offline: false) }
        return found
    }

    /// The forecast as it came, to be read by `Forecast` and kept for when there is no internet.
    public static func forecast(latitude: Double, longitude: Double, zone: String) async throws -> Data {
        func degrees(_ value: Double) -> String { String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), value) }
        return try await get("https://api.open-meteo.com/v1/forecast", [
            "latitude": degrees(latitude), "longitude": degrees(longitude), "timezone": zone, "timeformat": "unixtime",
            "current": "temperature_2m,apparent_temperature,is_day,weather_code",
            "minutely_15": "precipitation,weather_code", "forecast_minutely_15": "12",
            "hourly": "temperature_2m,weather_code,precipitation,precipitation_probability,is_day", "forecast_hours": "24",
            "daily": "weather_code,temperature_2m_max,temperature_2m_min", "forecast_days": "4",
        ])
    }

    private static func get(_ address: String, _ query: [String: String]) async throws -> Data {
        var parts = URLComponents(string: address)
        parts?.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        // A "+" would be read as a space.
        let encoded = parts?.percentEncodedQuery
        parts?.percentEncodedQuery = encoded?.replacingOccurrences(of: "+", with: "%2B")
        guard let url = parts?.url else { throw Failure(offline: false) }
        do {
            let (data, response) = try await session.data(from: url)
            // Far more than either answers with.
            guard (response as? HTTPURLResponse)?.statusCode == 200, data.count < 500_000 else { throw Failure(offline: false) }
            return data
        } catch let error as URLError {
            throw Failure(offline: [.notConnectedToInternet, .networkConnectionLost, .dataNotAllowed, .cannotFindHost, .dnsLookupFailed].contains(error.code))
        }
    }
}
