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

## CLI

```
make cli    # builds snapname-cli/.build/release/snapname

snapname suggest [--json] <file>               # print the new name without renaming
snapname rename [--force] [--dry-run] <file>...  # rename and tag each file
```

Shared options: `--provider apple|ollama|keywords` (default `apple`), `--lang english|localized|bilingual` (default `bilingual`), `--ollama-url`, `--model`, `--send-image` (send the image to Ollama; off by default), `--no-timestamp`, `--max-length <n>` (default 60), `--timeout <seconds>` (default 4).

`rename` prints `old -> new` per file, reports failures on stderr and exits 1 if any file failed.
