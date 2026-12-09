import CoreLocation
import Foundation
import MapKit

/// Turns where a photo was taken into a short place name.
public protocol PlaceLookup: Sendable {
    func place(latitude: Double, longitude: Double, language: NameLanguage) async -> String?
}

/// Apple's map service (the coordinates leave the Mac). Any failure, or no answer in time, gives no place.
public struct MapKitPlaceLookup: PlaceLookup {
    public static let timeout: Duration = .seconds(5)

    public init() {}

    public func place(latitude: Double, longitude: Double, language: NameLanguage) async -> String? {
        await withTaskGroup(of: String?.self) { group in
            group.addTask { await Self.lookUp(latitude, longitude, language) }
            group.addTask {
                try? await Task.sleep(for: Self.timeout)
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }

    private static func lookUp(_ latitude: Double, _ longitude: Double, _ language: NameLanguage) async -> String? {
        guard let request = MKReverseGeocodingRequest(location: CLLocation(latitude: latitude, longitude: longitude))
        else { return nil }
        request.preferredLocale = Locale(identifier: language == .localized ? "ja_JP" : "en_US")
        guard let item = try? await request.mapItems.first else { return nil }
        return Self.pick(name: item.name, city: item.addressRepresentations?.cityName)
    }

    /// The item's name is the neighborhood ("Ebisu") unless it is a street address; then the city.
    static func pick(name: String?, city: String?) -> String? {
        for candidate in [name, city] {
            guard let text = candidate?.trimmingCharacters(in: .whitespaces), !text.isEmpty else { continue }
            if text.contains(where: \.isNumber) { continue }
            return text
        }
        return nil
    }
}
