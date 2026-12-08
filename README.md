# snapname

snapname is a macOS app that renames screenshots based on their content, using on-device text recognition and image classification to suggest short, meaningful file names.

## Development

```
make test
```

## CLI

```
make cli    # builds snapname-cli/.build/release/snapname

snapname suggest [--json] <file>               # print the new name without renaming
snapname rename [--force] [--dry-run] <file>...  # rename and tag each file
```

Shared options: `--provider apple|ollama|keywords` (default `apple`), `--lang english|localized|bilingual` (default `bilingual`), `--ollama-url`, `--model`, `--send-image` (send the image to Ollama; off by default), `--no-timestamp`, `--max-length <n>` (default 60), `--timeout <seconds>` (default 4).

`rename` prints `old -> new` per file, reports failures on stderr and exits 1 if any file failed.
