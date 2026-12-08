import Foundation

/// アプリと CLI が共有する設定。
public struct SnapnameSettings: Codable, Sendable, Equatable {
    public var provider: ProviderSettings
    public var naming: NameOptions
    public var includeScreenRecordings: Bool

    public init(provider: ProviderSettings = .init(), naming: NameOptions = .init(), includeScreenRecordings: Bool = false) {
        self.provider = provider
        self.naming = naming
        self.includeScreenRecordings = includeScreenRecordings
    }

    private enum CodingKeys: String, CodingKey { case provider, naming, includeScreenRecordings }

    /// 項目ごとに読む。読めない・ない項目は既定値にして、残りは使う。
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        provider = (try? c.decode(ProviderSettings.self, forKey: .provider)) ?? ProviderSettings()
        naming = (try? c.decode(NameOptions.self, forKey: .naming)) ?? NameOptions()
        includeScreenRecordings = (try? c.decode(Bool.self, forKey: .includeScreenRecordings)) ?? false
    }
}
