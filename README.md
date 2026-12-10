# snapname

English | [日本語](docs/README.ja.md)

![snapname renames screenshots from what is on screen](docs/images/hero.png)

snapname is a macOS app that renames screenshots based on their content, using on-device text recognition and image classification to suggest short, meaningful file names.

## Install

Needs a Mac with Apple silicon and macOS 26 or later.

```
curl -fsSL https://raw.githubusercontent.com/shoot16625/snapname/main/scripts/install.sh | bash
```

or with Homebrew:

```
brew install --cask shoot16625/tap/snapname
```

Both put `Snapname.app` in `/Applications` and the `snapname` command on your PATH (the script links it into `/usr/local/bin`, or `~/.local/bin` when that is not writable). To remove what the script installed: `curl -fsSL https://raw.githubusercontent.com/shoot16625/snapname/main/scripts/install.sh | bash -s -- --uninstall`.

The app does not update itself. At launch and once a day it asks GitHub for the latest release (nothing about you or your files is sent) and, when there is a newer one, says so in the menu and once in a notification. Settings shows the version and can check now; update with `brew update && brew upgrade --cask snapname`, or run the install script again (the menu copies either command).

## Development

```
make test
```

## App

```
make app    # generates Snapname.xcodeproj with XcodeGen and builds build/Build/Products/Debug/Snapname.app
make run    # builds and opens the app
```

The Team ID and App Group ID are not stored in the repository. Provide them as the environment variables `SNAPNAME_TEAM_ID` and `SNAPNAME_APP_GROUP_ID`, or copy `Config/Local.xcconfig.example` to `Config/Local.xcconfig` (ignored by git) and edit it. Without them the app is signed ad hoc. A `make app` build has no application-groups entitlement, so it keeps its settings in its own Application Support folder; the release build (`make release`) has it and shares `settings.json` with the CLI through the App Group.

### Camera photos

Turn on "カメラの写真も対象にする" in Settings to name camera photos too, such as an iPhone's `IMG_1234.HEIC` sent by AirDrop (AirDrop puts them in Downloads, so watch that folder). A file counts as a camera photo when its metadata names the camera; screenshots are never treated as photos. A photo is named from what it shows, at the time it was taken, with the place in between: `2026-11-28_2015_ebisu_wine-glasses-counter.jpg`.

- Apple Intelligence looks at the photo itself on macOS 27 and later. On macOS 26 it only gets the image classifier's labels, so names are vaguer; Ollama or LM Studio with a vision model and "send the image" also see the photo.
- Screenshots with little text (a diagram, a chart, a game) are shown to Apple Intelligence on macOS 27 too; others are named from their text.
- The place comes from the photo's GPS through Apple's map service, so the coordinates leave the Mac. Turn off "撮影場所を名前に入れる" (or pass `--no-place` to the CLI) to keep everything on the Mac.
- Movies from the camera are not renamed.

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

Shared options: `--provider apple|ollama|lmstudio|keywords` (default `apple`), `--lang english|localized|bilingual` (default `bilingual`), `--ollama-url` (default `http://localhost:11434`), `--lmstudio-url` (default `http://localhost:1234`; start LM Studio's local server first), `--model` (the Ollama or LM Studio model, whichever is the provider), `--send-image` (send the image to Ollama or LM Studio; off by default), `--no-timestamp`, `--no-place` (leave a camera photo's place out of its name), `--max-length <n>` (default 60), `--timeout <seconds>` (default 4), `--debug` (print the prompt, each generator's answer and whether it was used to stderr; the app does the same when launched with `SNAPNAME_DEBUG=1`).

`rename` prints `old -> new` per file, reports failures on stderr and exits 1 if any file failed.

## Release

```
make release-check   # the same packaging, ad-hoc signed and not notarized
make release         # signed with Developer ID, notarized: dist/Snapname.zip and dist/snapname.rb
gh release create v<version> dist/Snapname.zip --generate-notes
```

`make release` needs `SNAPNAME_TEAM_ID` and `SNAPNAME_APP_GROUP_ID`, the team's "Developer ID Application" certificate in the keychain, and a notarytool profile made once with `xcrun notarytool store-credentials snapname-notary --apple-id <apple-id> --team-id <team-id>`. Copy `dist/snapname.rb` to `Casks/` in `shoot16625/homebrew-tap` after publishing. The version comes from `MARKETING_VERSION` in `project.yml`.
