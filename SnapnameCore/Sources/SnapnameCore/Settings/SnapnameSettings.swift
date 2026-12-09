import Foundation

/// アプリと CLI が共有する設定。
public struct SnapnameSettings: Codable, Sendable, Equatable {
    public var provider: ProviderSettings
    public var naming: NameOptions
    public var includeScreenRecordings: Bool
    /// Camera photos (an iPhone's IMG_1234.HEIC sent by AirDrop) are named too.
    public var includePhotos: Bool
    /// A photo's name gets the place it was taken (its coordinates are sent to Apple's map service).
    public var includePlace: Bool

    public init(
        provider: ProviderSettings = .init(), naming: NameOptions = .init(), includeScreenRecordings: Bool = false,
        includePhotos: Bool = false, includePlace: Bool = true
    ) {
        self.provider = provider
        self.naming = naming
        self.includeScreenRecordings = includeScreenRecordings
        self.includePhotos = includePhotos
        self.includePlace = includePlace
    }

    private enum CodingKeys: String, CodingKey { case provider, naming, includeScreenRecordings, includePhotos, includePlace }

    /// 項目ごとに読む。読めない・ない項目は既定値にして、残りは使う。
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        provider = (try? c.decode(ProviderSettings.self, forKey: .provider)) ?? ProviderSettings()
        naming = (try? c.decode(NameOptions.self, forKey: .naming)) ?? NameOptions()
        includeScreenRecordings = (try? c.decode(Bool.self, forKey: .includeScreenRecordings)) ?? false
        includePhotos = (try? c.decode(Bool.self, forKey: .includePhotos)) ?? false
        includePlace = (try? c.decode(Bool.self, forKey: .includePlace)) ?? true
    }
}
