# Plan 2 carry-over (from Plan 1 reviews)

Items found while reviewing Plan 1 (core + CLI) that Plan 2 (menu bar app) must address.

## Must land before undo / the watcher are wired
- Undo: check file identity (store `fileResourceIdentifierKey` or inode in `RenameRecord`, optional field) before moving a file back.
- Undo: record the added Spotlight keywords in `RenameRecord` and remove them on undo (spec §8).
- `ScreenCaptureDetector`: when `kMDItemIsScreenCapture` is explicitly false, do not fall through to the file-name check (spec §3).
- `Snapnamer.process`: tag/keyword/mark failures are swallowed by `try?`; add a warnings field so the app can show them.
- Cold start: the first run took 48 s (model/Vision load, outside the 4 s chain timeout). Warm up at app launch and bound the analysis step. Warm runs: ~2.9 s.
- `GeneratorChain.make`: also cap very large finite `timeoutSeconds` (≥ ~1.7e20 traps `Duration.seconds`; `snapname --timeout 1e30` crashes today).

## Should do
- Tags from the LLM: strip control characters and cap length (~40 chars).
- Tag de-duplication: `FileTagger.addTags` should ignore case like `NameFormatter`.
- Add an end-to-end test: real `VisionAnalyzer` on a fixture image → keywords chain → `process` (spec §11).
- `RENAME_EXCL` returns ENOTSUP on some SMB/exFAT volumes: document or handle.
- Timestamp prefix can become empty or start with "." for odd `timestampFormat` values; validate the format in settings.
- Validate `pathExtension` in `SafeRenamer`; `Slug.localized` keeps `\`.
- `isProcessed` accepts any value; capture `errno` inside the syscall closures.
- `--force` plus a failed rename clears a pre-existing processed mark.
- `Snapnamer.plan`'s KeywordGenerator retry branch is unreachable; remove or keep as a guard.
- Ollama with `"think": false` is untested against a live server; measure qwen3:4b against the 4 s budget.
- CLI: no rename history (not undoable), no App Group settings yet (spec §10, plan line 572).

## Left for later (after the Plan 2 live run)

- Naming quality: the on-device model often picks generic or sidebar words (e.g. a Terminal + Claude Code recording → `terminal-file-naming`, claude.ai → sometimes `base-ui-projects`). Most promising lever: pass the frontmost window title as a hint (needs the Screen Recording permission; make it opt-in in Settings). Decided not to do it in Plan 2.
- Recordings from older macOS versions carry neither the screen-capture xattr nor the QuickTime author `ReplayKitRecording`, so they are not detected.
- Renamed files gain a `com.apple.quarantine` xattr when renamed by the sandboxed app; check whether this matters (Plan 3).
- Mode C: the model sometimes repeats English keywords in the Japanese list, leaving fewer Japanese tags.
