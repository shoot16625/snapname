import ArgumentParser
import Foundation
import SnapnameCore

extension Provider: @retroactive ExpressibleByArgument {}
extension NameLanguage: @retroactive ExpressibleByArgument {}

struct CommonOptions: ParsableArguments {
    @Option(help: "Name generator: apple, ollama or keywords.")
    var provider: Provider = ProviderSettings().provider

    @Option(help: "Name language: english, localized or bilingual.")
    var lang: NameLanguage = NameOptions().language

    @Option(name: .customLong("ollama-url"), help: "Ollama base URL.")
    var ollamaURL: String = ProviderSettings().ollamaURL.absoluteString

    @Option(help: "Ollama model name.")
    var model: String = ProviderSettings().ollamaModel

    @Flag(name: .customLong("send-image"), help: "Send the image itself to Ollama (default: text only).")
    var sendImage = false

    @Flag(name: .customLong("no-timestamp"), help: "Leave the date and time out of the name.")
    var noTimestamp = false

    @Option(name: .customLong("max-length"), help: "Maximum length of the whole file name.")
    var maxLength: Int = NameOptions().maxLength

    @Option(help: "Seconds to wait for the generator before falling back to keywords.")
    var timeout: Double = ProviderSettings().timeoutSeconds

    private static func parseHTTPURL(_ string: String) -> URL? {
        guard let url = URL(string: string),
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = url.host, !host.isEmpty else { return nil }
        return url
    }

    mutating func validate() throws {
        guard Self.parseHTTPURL(ollamaURL) != nil else {
            throw ValidationError("--ollama-url must be an http or https URL with a host (e.g. http://localhost:11434)")
        }
        guard maxLength >= 1 else { throw ValidationError("--max-length must be at least 1") }
        guard timeout.isFinite, timeout > 0 else { throw ValidationError("--timeout must be a positive number of seconds") }
    }

    func providerSettings() -> ProviderSettings {
        ProviderSettings(
            provider: provider,
            // validate() has already guaranteed this parses.
            ollamaURL: Self.parseHTTPURL(ollamaURL) ?? ProviderSettings().ollamaURL,
            ollamaModel: model,
            ollamaSendImage: sendImage,
            timeoutSeconds: timeout)
    }

    func nameOptions() -> NameOptions {
        NameOptions(language: lang, includeTimestamp: !noTimestamp, maxLength: maxLength)
    }

    /// Spec §5: tell the user when text (and optionally the image) leaves this Mac.
    func remoteWarning() -> String? {
        let settings = providerSettings()
        guard settings.provider == .ollama,
              OllamaGenerator(baseURL: settings.ollamaURL, model: settings.ollamaModel).isRemote,
              let host = settings.ollamaURL.host else { return nil }
        return "warning: screen text (and the image, if --send-image) will be sent to \(host)"
    }

    func warnIfRemote() {
        if let warning = remoteWarning() { printError(warning) }
    }

    func makeSnapnamer() -> Snapnamer {
        Snapnamer(chain: .make(providerSettings()), options: nameOptions())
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
            options.warnIfRemote()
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
            options.warnIfRemote()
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
