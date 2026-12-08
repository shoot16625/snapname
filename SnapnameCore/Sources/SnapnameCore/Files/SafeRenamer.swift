import Darwin
import Foundation

public enum RenameError: Error, Equatable {
    case fileMissing
    case exhausted
    case invalidName
    case system(Int32)
}

public enum SafeRenamer {
    /// A single path component: not empty, not "." or "..", no "/" and no NUL.
    private static func isValidComponent(_ name: String) -> Bool {
        !name.isEmpty && name != "." && name != ".." && !name.contains("/") && !name.contains("\0")
    }

    /// Renames `source` within its own folder to `{base}.{ext}`, never replacing an existing file.
    /// On a name collision it tries `{base}-2.{ext}` ... `{base}-99.{ext}`.
    /// The check and the rename are one atomic step (`renamex_np` with `RENAME_EXCL`).
    @discardableResult
    public static func rename(_ source: URL, toBaseName base: String, pathExtension: String) throws -> URL {
        guard isValidComponent(base) else { throw RenameError.invalidName }
        let folder = source.deletingLastPathComponent()
        let suffix = pathExtension.isEmpty ? "" : ".\(pathExtension)"

        for n in 1...99 {
            let name = n == 1 ? "\(base)\(suffix)" : "\(base)-\(n)\(suffix)"
            if name == source.lastPathComponent { return source }
            let destination = folder.appendingPathComponent(name)

            let result = source.withUnsafeFileSystemRepresentation { src in
                destination.withUnsafeFileSystemRepresentation { dst in
                    renamex_np(src!, dst!, UInt32(RENAME_EXCL))
                }
            }
            if result == 0 { return destination }
            switch errno {
            case EEXIST: continue
            case ENOENT: throw RenameError.fileMissing
            case let code: throw RenameError.system(code)
            }
        }
        throw RenameError.exhausted
    }

    /// Renames `src` to exactly `dst`, never replacing an existing file.
    /// ENOENT becomes `.fileMissing`; any other failure (including EEXIST) is `.system(errno)`.
    public static func renameExact(_ src: URL, to dst: URL) throws {
        guard isValidComponent(dst.lastPathComponent) else { throw RenameError.invalidName }
        let result = src.withUnsafeFileSystemRepresentation { s in
            dst.withUnsafeFileSystemRepresentation { d in
                renamex_np(s!, d!, UInt32(RENAME_EXCL))
            }
        }
        if result == 0 { return }
        switch errno {
        case ENOENT: throw RenameError.fileMissing
        case let code: throw RenameError.system(code)
        }
    }
}
