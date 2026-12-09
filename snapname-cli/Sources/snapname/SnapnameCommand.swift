import ArgumentParser
import Foundation
import SnapnameCore

extension Provider: @retroactive ExpressibleByArgument {}
extension NameLanguage: @retroactive ExpressibleByArgument {}

struct CommonOptions: ParsableArguments {
    @Option(help: "Name generator: apple, ollama, lmstudio or keywords.")
    var provider: Provider?

    @Option(help: "Name language: english, localized or bilingual.")
    var lang: NameLanguage?

    @Option(name: .customLong("ollama-url"), help: "Ollama base URL.")
    var ollamaURL: String?

    @Option(name: .customLong("lmstudio-url"), help: "LM Studio server URL.")
    var lmStudioURL: String?

    @Option(help: "Model name for Ollama or LM Studio (whichever is the provider).")
    var model: String?

    @Flag(name: .customLong("send-image"), help: "Send the image itself to Ollama or LM Studio (default: text only).")
    var sendImage = false

    @Flag(name: .customLong("no-place"), help: "Leave a camera photo's shooting place out of its name (no map lookup).")
    var noPlace = false

    @Flag(name: .customLong("no-timestamp"), help: "Leave the date and time out of the name.")
    var noTimestamp = false

    @Option(name: .customLong("max-length"), help: "Maximum length of the whole file name.")
    var maxLength: Int?

    @Option(help: "Seconds to wait for the generator before falling back to keywords.")
    var timeout: Double?

    @Flag(help: "Print the prompt, each generator's answer and why it was used or rejected (on stderr).")
    var debug = false

    private static func parseHTTPURL(_ string: String) -> URL? {
        guard let url = URL(string: string),
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = url.host, !host.isEmpty else { return nil }
        return url
    }

    /// Only the options that were given are checked.
    mutating func validate() throws {
        if let ollamaURL, Self.parseHTTPURL(ollamaURL) == nil {
            throw ValidationError("--ollama-url must be an http or https URL with a host (e.g. http://localhost:11434)")
        }
        if let lmStudioURL, Self.parseHTTPURL(lmStudioURL) == nil {
            throw ValidationError("--lmstudio-url must be an http or https URL with a host (e.g. http://localhost:1234)")
        }
        if let maxLength, maxLength < 1 { throw ValidationError("--max-length must be at least 1") }
        if let timeout, !(timeout.isFinite && timeout > 0) {
            throw ValidationError("--timeout must be a positive number of seconds")
        }
    }

    /// The shared settings file (found through the App Group ID), or the defaults if there is none.
    static func loadSharedSettings() -> SnapnameSettings {
        guard let executableURL = Bundle.main.executableURL,
              let groupID = SettingsLocation.appGroupIDForCLI(
                environment: ProcessInfo.processInfo.environment, executableURL: executableURL) else { return SnapnameSettings() }
        let url = SettingsLocation.sharedFileURL(home: FileManager.default.homeDirectoryForCurrentUser, appGroupID: groupID)
        return SettingsStore(fileURL: url).load()
    }

    /// Overrides `base` with only the options that were given.
    func resolve(base: SnapnameSettings) -> SnapnameSettings {
        var s = base
        if let provider { s.provider.provider = provider }
        // validate() has already guaranteed this parses.
        if let ollamaURL, let url = Self.parseHTTPURL(ollamaURL) { s.provider.ollamaURL = url }
        if let lmStudioURL, let url = Self.parseHTTPURL(lmStudioURL) { s.provider.lmStudioURL = url }
        if let model {
            if s.provider.provider == .lmstudio { s.provider.lmStudioModel = model } else { s.provider.ollamaModel = model }
        }
        if sendImage { s.provider.ollamaSendImage = true }
        if let timeout { s.provider.timeoutSeconds = timeout }
        if let lang { s.naming.language = lang }
        if noTimestamp { s.naming.includeTimestamp = false }
        if noPlace { s.includePlace = false }
        if let maxLength { s.naming.maxLength = maxLength }
        return s
    }

    /// Spec §5: tell the user when text (and optionally the image) leaves this Mac.
    func remoteWarning(for settings: SnapnameSettings) -> String? {
        let provider = settings.provider
        let url: URL
        switch provider.provider {
        case .ollama: url = provider.ollamaURL
        case .lmstudio: url = provider.lmStudioURL
        case .apple, .keywords: return nil
        }
        guard OllamaGenerator(baseURL: url, model: "").isRemote, let host = url.host else { return nil }
        // ollamaSendImage may come from --send-image or from the shared settings file.
        let what = provider.ollamaSendImage ? "screen text and the image (image sending is on)" : "screen text"
        return "warning: \(what) will be sent to \(host)"
    }

    /// Resolves against the shared settings, warns if needed, and builds the Snapnamer.
    func makeSnapnamer() -> Snapnamer {
        let settings = resolve(base: Self.loadSharedSettings())
        if let warning = remoteWarning(for: settings) { printError(warning) }
        // GeneratorChain traces to stderr when this is set.
        if debug { setenv("SNAPNAME_DEBUG", "1", 1) }
        return Snapnamer(
            chain: .make(settings.provider, language: settings.naming.language), options: settings.naming,
            placeLookup: settings.includePlace ? MapKitPlaceLookup() : nil)
    }
}

func describe(_ error: Error) -> String {
    switch error {
    case SnapnameError.fileMissing, RenameError.fileMissing: "file not found"
    case SnapnameError.alreadyProcessed: "already processed (use --force)"
    case SnapnameError.noName: "could not build a name"
    case RenameError.exhausted: "could not find a free name"
    case RenameError.system(let code): "rename failed: \(String(cString: strerror(code)))"
    default: error.localizedDescription
    }
}

func printError(_ message: String) {
    FileHandle.standardError.write(Data((message + "\n").utf8))
}

@main
struct SnapnameCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "snapname",
        abstract: "Rename screenshots from their content.",
        subcommands: [Rename.self, Suggest.self])
}

extension SnapnameCommand {
    struct Rename: AsyncParsableCommand {
        static let configuration = CommandConfiguration(abstract: "Rename files and tag them.")

        @OptionGroup var options: CommonOptions

        @Flag(help: "Process files even if already processed.")
        var force = false

        @Flag(name: .customLong("dry-run"), help: "Print the new names without renaming.")
        var dryRun = false

        @Argument(help: "Image files to rename.")
        var files: [String]

        func run() async throws {
            let snapnamer = options.makeSnapnamer()
            var failed = false
            for path in files {
                let url = URL(fileURLWithPath: path)
                do {
                    let newName: String
                    if dryRun {
                        newName = try await snapnamer.plan(fileAt: url, appName: nil).fileName
                    } else {
                        newName = try await snapnamer.process(fileAt: url, appName: nil, force: force).renamedURL.lastPathComponent
                    }
                    print("\(url.lastPathComponent) -> \(newName)")
                } catch {
                    printError("\(path): \(describe(error))")
                    failed = true
                }
            }
            if failed { throw ExitCode.failure }
        }
    }

    struct Suggest: AsyncParsableCommand {
        static let configuration = CommandConfiguration(abstract: "Print the name that would be used, without renaming.")

        @OptionGroup var options: CommonOptions

        @Flag(help: "Print JSON with fileName, tags and usedGenerator.")
        var json = false

        @Argument(help: "Image file.")
        var file: String

        func run() async throws {
            let url = URL(fileURLWithPath: file)
            let plan: NamePlan
            do {
                plan = try await options.makeSnapnamer().plan(fileAt: url, appName: nil)
            } catch {
                printError("\(file): \(describe(error))")
                throw ExitCode.failure
            }
            if json {
                let object: [String: Any] = ["fileName": plan.fileName, "tags": plan.tags, "usedGenerator": plan.usedGenerator]
                let data = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes])
                print(String(decoding: data, as: UTF8.self))
            } else {
                print(plan.fileName)
            }
        }
    }
}
