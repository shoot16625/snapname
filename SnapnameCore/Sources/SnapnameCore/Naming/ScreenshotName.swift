import Foundation

/// The file names macOS gives screenshots and screen recordings.
public enum ScreenshotName {
    /// A date `yyyy-MM-dd`, a space (or " at "), then a time `h.mm.ss` (or `h:mm:ss`), with an optional
    /// AM/PM/午前/午後 before the time. Whatever comes before (the prefix, e.g. "ss_") or after
    /// (" PM", " (2)") does not matter. `\s` covers the narrow no-break space macOS puts before "PM".
    private static let timestampPattern =
        #"\d{4}-\d{2}-\d{2}\s+(?:at\s+)?(?:(?:AM|PM|午前|午後)\s*)?\d{1,2}[.:]\d{2}[.:]\d{2}"#

    /// Whether `baseName` (without the extension) still contains the date and time macOS put there.
    /// A screenshot the user renamed by hand no longer does, even though it keeps the screen-capture attribute.
    public static func hasDefaultTimestamp(_ baseName: String) -> Bool {
        baseName.range(of: timestampPattern, options: .regularExpression) != nil
    }
}
