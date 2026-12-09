# snapname

snapname is a macOS app that renames screenshots based on their content, using on-device text recognition and image classification to suggest short, meaningful file names.

## Development

```
make test
```

## App

```
make app    # generates Snapname.xcodeproj with XcodeGen and builds build/Build/Products/Debug/Snapname.app
make run    # builds and opens the app
```

The Team ID and App Group ID are not stored in the repository. Provide them as the environment variables `SNAPNAME_TEAM_ID` and `SNAPNAME_APP_GROUP_ID`, or copy `Config/Local.xcconfig.example` to `Config/Local.xcconfig` (ignored by git) and edit it. Without them the app is signed ad hoc. The App Group ID only takes effect once the app has the application-groups entitlement (planned for Plan 3); until then the app keeps its settings in its own Application Support folder.

### Verified by hand (first live run, 2026-12-08)

macOS 27, Apple Intelligence on, screenshots saved to `~/Pictures` without the floating thumbnail, app built with `make app` (ad-hoc signed).

| Check | Result |
|---|---|
| ⌘⇧4 screenshot is renamed, notification shown, Finder tags added | Pass — about 4 s after the file appeared |
| Undo from the notification | Pass — original name back, tags and keywords removed, not renamed again |
| Edit name from the notification | Pass — renamed to the typed name, history updated |
| First screenshot right after launch | Pass — 5 s (48 s before the launch warm-up) |
| Screenshot taken while paused, then resume | Pass — left untouched |
| "Name unprocessed screenshots…" | Pass — counts only files that still have the macOS date-time name (10, not the 6 renamed by hand); cancel changes nothing; confirm renamed all 10 |
| Language "English only" | Pass — English-only tags |
| Plain image (no screenshot marker) placed in the folder | Pass — left untouched |
| Spotlight search by a Japanese tag (`mdfind`) | Pass |
| Pre-existing screenshot edited in Preview and saved | Pass — left untouched |

Fixed during the run: hand-renamed screenshots were offered for bulk naming; names used the browser's name ("google-chrome") instead of the page content; language mode C produced English-only tags; onboarding did not explain how to find the screenshot folder.

## CLI

```
make cli    # builds snapname-cli/.build/release/snapname

snapname suggest [--json] <file>               # print the new name without renaming
snapname rename [--force] [--dry-run] <file>...  # rename and tag each file
```

Shared options: `--provider apple|ollama|lmstudio|keywords` (default `apple`), `--lang english|localized|bilingual` (default `bilingual`), `--ollama-url` (default `http://localhost:11434`), `--lmstudio-url` (default `http://localhost:1234`; start LM Studio's local server first), `--model` (the Ollama or LM Studio model, whichever is the provider), `--send-image` (send the image to Ollama or LM Studio; off by default), `--no-timestamp`, `--max-length <n>` (default 60), `--timeout <seconds>` (default 4), `--debug` (print the prompt, each generator's answer and whether it was used to stderr; the app does the same when launched with `SNAPNAME_DEBUG=1`).

`rename` prints `old -> new` per file, reports failures on stderr and exits 1 if any file failed.
