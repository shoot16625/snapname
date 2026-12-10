import CoreLocation
import Foundation
import MapKit

/// Where a photo was taken: the name that goes in the file name, and every name to tag it with
/// (the bilingual setting tags it in English and in Japanese).
public struct PhotoPlace: Sendable, Equatable {
    public var name: String
    public var tags: [String]

    public init(name: String, tags: [String]? = nil) {
        self.name = name
        self.tags = tags ?? [name]
    }
}

/// Turns where a photo was taken into a short place name.
public protocol PlaceLookup: Sendable {
    func place(latitude: Double, longitude: Double, language: NameLanguage) async -> PhotoPlace?
}

/// Apple's map service (the coordinates leave the Mac). Any failure, or no answer in time, gives no place.
/// The bilingual setting asks twice, in English (for the name) and in Japanese (for a second tag).
public struct MapKitPlaceLookup: PlaceLookup {
    public static let timeout: Duration = .seconds(5)

    public init() {}

    public func place(latitude: Double, longitude: Double, language: NameLanguage) async -> PhotoPlace? {
        await withTaskGroup(of: PhotoPlace?.self) { group in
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

    private static func lookUp(_ latitude: Double, _ longitude: Double, _ language: NameLanguage) async -> PhotoPlace? {
        switch language {
        case .english:
            return await name(latitude, longitude, locale: "en_US").map { PhotoPlace(name: $0) }
        case .localized:
            return await name(latitude, longitude, locale: "ja_JP").map { PhotoPlace(name: $0) }
        case .bilingual:
            async let english = name(latitude, longitude, locale: "en_US")
            async let japanese = name(latitude, longitude, locale: "ja_JP")
            let (en, ja) = await (english, japanese)
            guard let name = en ?? ja else { return nil }
            return PhotoPlace(name: name, tags: [en, ja].compactMap { $0 })
        }
    }

    private static func name(_ latitude: Double, _ longitude: Double, locale: String) async -> String? {
        guard let request = MKReverseGeocodingRequest(location: CLLocation(latitude: latitude, longitude: longitude))
        else { return nil }
        request.preferredLocale = Locale(identifier: locale)
        guard let item = try? await request.mapItems.first else { return nil }
        return Self.pick(name: item.name, city: item.addressRepresentations?.cityName)
    }

    /// The neighborhood from the item's name, which is often a street address ("12, Tsukiji 3-Chōme",
    /// "築地3丁目12"): its numbers and block words are dropped ("Tsukiji", "築地"). The city when nothing is left.
    static func pick(name: String?, city: String?) -> String? {
        for candidate in [name.flatMap(neighborhood), city] {
            guard let text = candidate?.trimmingCharacters(in: .whitespaces), !text.isEmpty else { continue }
            if text.contains(where: \.isNumber) { continue }
            return text
        }
        return nil
    }

    private static let digits = Set("0123456789０１２３４５６７８９")
    private static let blockWords: Set<String> = ["chōme", "chome", "丁目", "番地", "番", "号"]

    /// The first part of an address-like name that has a word left once every word is cut at its first digit.
    static func neighborhood(_ name: String) -> String? {
        for part in name.split(whereSeparator: { $0 == "," || $0 == "、" }) {
            let words = part.split(separator: " ").compactMap { word -> String? in
                let kept = String(word.prefix { !digits.contains($0) }).trimmingCharacters(in: .punctuationCharacters)
                return kept.isEmpty || blockWords.contains(kept.lowercased()) ? nil : kept
            }
            if !words.isEmpty { return words.joined(separator: " ") }
        }
        return nil
    }
}
