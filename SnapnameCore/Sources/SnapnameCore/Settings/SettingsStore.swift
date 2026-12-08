import Foundation

public struct SettingsStore: Sendable {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    /// ファイルがない・壊れているときは既定値。
    public func load() -> SnapnameSettings {
        guard let data = try? Data(contentsOf: fileURL),
              let settings = try? JSONDecoder().decode(SnapnameSettings.self, from: data) else { return SnapnameSettings() }
        return settings
    }

    /// 親フォルダを作り、atomic に書く。
    public func save(_ settings: SnapnameSettings) throws {
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(settings).write(to: fileURL, options: .atomic)
    }
}

/// 設定ファイルの場所。App Group の ID は書かず、環境変数か Info.plist から取る。
public enum SettingsLocation {
    public static let infoPlistKey = "SnapnameAppGroupID"
    public static let environmentKey = "SNAPNAME_APP_GROUP_ID"

    public static func sharedFileURL(home: URL, appGroupID: String) -> URL {
        home.appendingPathComponent("Library/Group Containers/\(appGroupID)/settings.json")
    }

    /// 空、または展開されていない `$(` を含む値は nil。
    public static func appGroupID(infoDictionary: [String: Any]?) -> String? {
        guard let value = infoDictionary?[infoPlistKey] as? String,
              !value.isEmpty, !value.contains("$(") else { return nil }
        return value
    }

    /// 1. 環境変数、2. 実行ファイルを含む `*.app` の Info.plist、3. nil。
    public static func appGroupIDForCLI(environment: [String: String], executableURL: URL) -> String? {
        if let id = environment[environmentKey], !id.isEmpty { return id }
        var dir = executableURL.resolvingSymlinksInPath().deletingLastPathComponent()
        while dir.pathComponents.count > 1 {
            if dir.pathExtension == "app" {
                let plist = dir.appendingPathComponent("Contents/Info.plist")
                let info = NSDictionary(contentsOf: plist) as? [String: Any]
                return appGroupID(infoDictionary: info)
            }
            dir = dir.deletingLastPathComponent()
        }
        return nil
    }
}
