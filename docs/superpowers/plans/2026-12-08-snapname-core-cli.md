# snapname Plan 1: SnapnameCore と CLI 実装計画

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 画像（と画面収録）を読み取って名前とタグを作り、安全にファイル名を付け替える `SnapnameCore` と、それを使う CLI `snapname`（`rename` / `suggest`）を作る。

**Architecture:** `SnapnameCore` は Swift Package。読み取り（Vision）→ 名前の案（LLM の鎖: 選んだ LLM → 語の抽出）→ 名前の整形 → 上書きしない rename → タグと処理済みの印 → 履歴、の順に小さな型に分ける。外部（Vision・LLM・ファイル）とのつなぎ目は protocol にして、テストではモックを使う。CLI は別の Swift Package `snapname-cli` で、`SnapnameCore` をパスで依存する。

**Tech Stack:** Swift 6.2 以上（手元は 6.4 / Xcode 27.2）、macOS 26 以上、Vision、FoundationModels、NaturalLanguage、AVFoundation、swift-argument-parser（Apache-2.0）、XCTest。

**Spec:** `docs/superpowers/specs/2026-12-08-snapname-design.md`

**この計画の範囲:** 設計書の §4〜§7、§8 の履歴と取り消し（通知は除く）、§10 の CLI（App Group の設定の読み出しは除く）、§11。メニューバーのアプリ・フォルダの監視・通知・設定画面は Plan 2、署名・配布・install.sh・Sparkle は Plan 3 で書く。

## Global Constraints

- 対象 OS は macOS 26 以上（`platforms: [.macOS(.v26)]`）
- 依存は MIT と両立するライセンスだけ（MIT・BSD・Apache-2.0）。この計画で足すのは swift-argument-parser だけ
- 画像を端末の外に送らない。Ollama に画像を渡すのは `sendImage == true` のときだけ（既定 false）
- 名前の形は `{日時}_{slug}.{拡張子}`。日時の既定は `yyyy-MM-dd_HHmm`、名前全体（拡張子を含む）の上限は既定 60 文字
- slug は英小文字・数字・ハイフンだけ（言語の設定が `.localized` のときを除く）
- 言語の設定は `.english`（設計書の A）・`.localized`（B）・`.bilingual`（C）。既定は `.bilingual`
- 同じ名前があれば `-2`、`-3` を付ける。上書きは決してしない
- 処理済みの印は拡張属性 `party.yoriai.snapname.processed`。目印のタグは付けない
- LLM の時間切れは既定 4 秒
- 履歴は 20 件、JSON。画像や読み取った文字は持たない
- `.xcodeproj` はコミットしない（この計画では作らない）
- LICENSE は MIT

## Review Focus

1. **文字のない画像**（写真・図だけのスクショ）や、言語が `.english` で日本語しかない画像 → slug が空にならず、分類の語かアプリ名か `screenshot` になる（Task 6 の `testFallbackUsesLabelsWhenNoText` ほか）
2. **LLM がおかしな出力を返す**（`../`、`/`、絵文字、200 文字、空、JSON でない）→ 整形で無害になり、空なら次の手段に落ちる。パスの外に出る名前は作らない（Task 2 の `testSlugStripsPathSeparators`、Task 7 の `testChainSkipsEmptySlug`）
3. **付け替え先が既にある・同時に作られる** → 上書きせず `-2` へ（Task 4 の `testRenameNeverOverwritesExisting`）
4. **処理の途中でファイルが消えた・利用者が名前を変えた** → 何もせず `.fileMissing` を返し、他のファイルに触れない（Task 9 の `testProcessSkipsVanishedFile`）
5. **Ollama が起動していない・遅い** → 4 秒以内に語の抽出に落ちる（Task 7 の `testChainFallsBackOnTimeout`）

---

## ファイルの構成

```
snapname/
  LICENSE                                  # MIT（Task 1）
  README.md                                # 概要とビルドの仕方（Task 1、Task 10 で CLI を追記）
  .gitignore                               # .build/ *.xcodeproj DerivedData .DS_Store
  Makefile                                 # make test / make cli
  SnapnameCore/
    Package.swift
    Sources/SnapnameCore/
      Model/NameOptions.swift              # NameLanguage, NameOptions
      Model/NameSuggestion.swift           # NameSuggestion
      Model/ImageAnalysis.swift            # ImageAnalysis
      Naming/Slug.swift                    # 文字列 → slug、ファイル名に使える文字への整形
      Naming/NameFormatter.swift           # 日時 + slug + 拡張子、長さの切り詰め、タグ
      Files/ExtendedAttributes.swift       # 拡張属性の読み書き
      Files/SafeRenamer.swift              # RENAME_EXCL での付け替えと -2 -3
      Files/FileTagger.swift               # Finder タグ、Spotlight のキーワード、処理済みの印
      Files/ScreenCaptureDetector.swift    # スクショかどうか
      Analysis/ImageAnalyzer.swift         # protocol と VisionAnalyzer
      Analysis/VideoFrames.swift           # 画面収録から 3 フレーム
      Generation/NameGenerator.swift       # protocol
      Generation/Prompt.swift              # LLM への指示文
      Generation/KeywordGenerator.swift    # LLM なしの名前
      Generation/OllamaGenerator.swift
      Generation/FoundationModelsGenerator.swift
      Generation/GeneratorChain.swift      # 順番・時間切れ・空の出力
      History/RenameRecord.swift
      History/HistoryStore.swift           # JSON、20 件、取り消し
      Snapnamer.swift                      # 全体の流れ
    Tests/SnapnameCoreTests/
      Support/FixtureImage.swift           # テスト用の画像を描く
      Support/TempDirectory.swift
      Support/MockGenerator.swift
      Support/StubURLProtocol.swift
      SlugTests.swift NameFormatterTests.swift SafeRenamerTests.swift FileTaggerTests.swift
      ScreenCaptureDetectorTests.swift VisionAnalyzerTests.swift KeywordGeneratorTests.swift
      OllamaGeneratorTests.swift GeneratorChainTests.swift HistoryStoreTests.swift SnapnamerTests.swift
  snapname-cli/
    Package.swift
    Sources/snapname/SnapnameCommand.swift
    Tests/snapnameTests/CLIOptionsTests.swift
```

---

### Task 1: リポジトリの土台と名前の型

**Files:**
- Create: `LICENSE`, `README.md`, `.gitignore`, `Makefile`
- Create: `SnapnameCore/Package.swift`
- Create: `SnapnameCore/Sources/SnapnameCore/Model/NameOptions.swift`, `Model/NameSuggestion.swift`, `Model/ImageAnalysis.swift`
- Test: `SnapnameCore/Tests/SnapnameCoreTests/ModelTests.swift`

**Interfaces:**
- Produces:
  - `public enum NameLanguage: String, Codable, Sendable, CaseIterable { case english, localized, bilingual }`
  - `public struct NameOptions: Codable, Sendable, Equatable { var language: NameLanguage = .bilingual; var includeTimestamp = true; var timestampFormat = "yyyy-MM-dd_HHmm"; var maxLength = 60; public init(...) /* 全項目に既定値 */ }`
  - `public struct NameSuggestion: Codable, Sendable, Equatable { var slug: String; var slugLocalized: String?; var keywords: [String] }`
  - `public struct ImageAnalysis: Sendable, Equatable { var recognizedText: String; var labels: [String]; var appName: String? }`

- [ ] **Step 1: 土台のファイルを作る**

`LICENSE` は MIT（著作権者 `shoot16625`、2026 年）。`.gitignore` は `.build/`、`*.xcodeproj`、`DerivedData/`、`.DS_Store`、`.swiftpm/`。`Makefile` は `test:`（`cd SnapnameCore && swift test`）と `cli:`（`cd snapname-cli && swift build -c release`）。`README.md` は 1 段落の説明と `make test`。`Package.swift` は swift-tools-version 6.2、`platforms: [.macOS(.v26)]`、ライブラリ `SnapnameCore` とテストターゲット `SnapnameCoreTests`（`resources` なし）。

- [ ] **Step 2: 失敗するテストを書く**

```swift
func testNameOptionsDefaults() {
    let o = NameOptions()
    XCTAssertEqual(o.language, .bilingual)
    XCTAssertTrue(o.includeTimestamp)
    XCTAssertEqual(o.timestampFormat, "yyyy-MM-dd_HHmm")
    XCTAssertEqual(o.maxLength, 60)
}
func testNameSuggestionRoundTripsJSON() throws {
    let s = NameSuggestion(slug: "slack-error", slugLocalized: "スラックのエラー", keywords: ["slack", "エラー"])
    XCTAssertEqual(try JSONDecoder().decode(NameSuggestion.self, from: JSONEncoder().encode(s)), s)
}
```

- [ ] **Step 3: 失敗を確かめる** — Run: `make test` / Expected: FAIL（`NameOptions` がない）
- [ ] **Step 4: 3 つの型を書く**（上の Interfaces のとおり。すべて `public`）
- [ ] **Step 5: 通ることを確かめる** — Run: `make test` / Expected: PASS
- [ ] **Step 6: Commit** — `git add -A && git commit -m "chore: scaffold SnapnameCore package and name models"`

---

### Task 2: slug を作る

**Files:**
- Create: `SnapnameCore/Sources/SnapnameCore/Naming/Slug.swift`
- Test: `SnapnameCore/Tests/SnapnameCoreTests/SlugTests.swift`

**Interfaces:**
- Produces:
  - `public enum Slug { static func ascii(_ text: String) -> String; static func localized(_ text: String) -> String }`
  - `ascii`: ラテン文字の発音記号を外し（`é` → `e`）、英小文字・数字以外を区切りとみなしてハイフン 1 つにまとめ、前後のハイフンを除く。日本語など変換できない文字は消える
  - `localized`: `/`、`:`、`\0`、制御文字、絵文字を除き、空白の連続をハイフン 1 つにし、前後の `.` `-` と空白を除く。日本語は残す

- [ ] **Step 1: 失敗するテストを書く**

```swift
func testAsciiLowercasesAndHyphenates() { XCTAssertEqual(Slug.ascii("Slack Deploy  Error!"), "slack-deploy-error") }
func testAsciiStripsDiacritics() { XCTAssertEqual(Slug.ascii("Café Menü"), "cafe-menu") }
func testAsciiDropsJapanese() { XCTAssertEqual(Slug.ascii("エラー error 画面"), "error") }
func testSlugStripsPathSeparators() {
    XCTAssertEqual(Slug.ascii("../../etc/passwd"), "etc-passwd")
    XCTAssertEqual(Slug.localized("../秘密/メモ:1"), "秘密メモ1")
}
func testAsciiEmptyForEmojiOnly() { XCTAssertEqual(Slug.ascii("🎉🎉"), "") }
func testLocalizedKeepsJapaneseAndCollapsesSpaces() { XCTAssertEqual(Slug.localized("  デプロイ   エラー 🎉 "), "デプロイ-エラー") }
func testLocalizedTrimsLeadingDot() { XCTAssertEqual(Slug.localized(".隠し"), "隠し") }
```

- [ ] **Step 2: 失敗を確かめる** — Run: `cd SnapnameCore && swift test --filter SlugTests` / Expected: FAIL
- [ ] **Step 3: `Slug` を書く**（`applyingTransform(.stripDiacritics)` → 小文字 → `[a-z0-9]+` を取り出して `-` で結ぶ。`localized` は `/` と `:` を消してから処理）
- [ ] **Step 4: 通ることを確かめる** — 同じコマンド / Expected: PASS
- [ ] **Step 5: Commit** — `git commit -am "feat(core): slug sanitizing"`（新規ファイルは `git add` してから）

---

### Task 3: ファイル名とタグを組み立てる

**Files:**
- Create: `SnapnameCore/Sources/SnapnameCore/Naming/NameFormatter.swift`
- Test: `SnapnameCore/Tests/SnapnameCoreTests/NameFormatterTests.swift`

**Interfaces:**
- Consumes: `NameOptions`, `NameSuggestion`, `Slug`（Task 1・2）
- Produces:
  - `public struct NameFormatter: Sendable { init(options: NameOptions, timeZone: TimeZone = .current); func baseName(for: NameSuggestion, capturedAt: Date) -> String?; func fileName(for: NameSuggestion, capturedAt: Date, pathExtension: String) -> String?; func tags(for: NameSuggestion) -> [String] }`
  - `baseName` は拡張子なし。slug（`.localized` なら `slugLocalized` があればそれを `Slug.localized` で、なければ `slug` を `Slug.ascii` で）が空なら `nil`
  - 長さ: `{日時}_` と `.{拡張子}` を引いた残りに slug を収める。ハイフンの切れ目で切り、切れ目がなければ文字数で切る。数えるのは `Character` の数
  - `tags`: `.english` は ASCII だけの語、他は全部。前後の空白を除き、大文字小文字を無視して重複を除き、最大 8 個。順番は保つ
  - 日時は `DateFormatter`（`locale = en_US_POSIX`、渡された `timeZone`）。`includeTimestamp == false` なら `{slug}.{拡張子}`

- [ ] **Step 1: 失敗するテストを書く**

```swift
let tokyo = TimeZone(identifier: "Asia/Tokyo")!
let date = ISO8601DateFormatter().date(from: "2026-12-08T05:32:10Z")! // 東京 14:32
func testFileNameDefaultShape() {
    let f = NameFormatter(options: NameOptions(), timeZone: tokyo)
    XCTAssertEqual(f.fileName(for: .init(slug: "slack-deploy-error-dialog", slugLocalized: nil, keywords: []), capturedAt: date, pathExtension: "png"),
                   "2026-12-08_1432_slack-deploy-error-dialog.png")
}
func testFileNameTruncatesAtHyphen() {
    let f = NameFormatter(options: NameOptions(maxLength: 30), timeZone: tokyo)
    let name = f.fileName(for: .init(slug: "alpha-beta-gamma-delta", slugLocalized: nil, keywords: []), capturedAt: date, pathExtension: "png")!
    XCTAssertEqual(name, "2026-12-08_1432_alpha-beta.png")
    XCTAssertLessThanOrEqual(name.count, 30)
}
func testFileNameWithoutTimestamp() {
    let f = NameFormatter(options: NameOptions(includeTimestamp: false), timeZone: tokyo)
    XCTAssertEqual(f.fileName(for: .init(slug: "x-y", slugLocalized: nil, keywords: []), capturedAt: date, pathExtension: "mov"), "x-y.mov")
}
func testLocalizedUsesSlugLocalized() {
    let f = NameFormatter(options: NameOptions(language: .localized), timeZone: tokyo)
    XCTAssertEqual(f.fileName(for: .init(slug: "deploy-error", slugLocalized: "デプロイ エラー", keywords: []), capturedAt: date, pathExtension: "png"),
                   "2026-12-08_1432_デプロイ-エラー.png")
}
func testEmptySlugGivesNil() {
    XCTAssertNil(NameFormatter(options: NameOptions()).fileName(for: .init(slug: "🎉", slugLocalized: nil, keywords: []), capturedAt: date, pathExtension: "png"))
}
func testTagsEnglishOnlyDropsJapanese() {
    let s = NameSuggestion(slug: "a", slugLocalized: nil, keywords: ["Slack", "エラー", "slack", " deploy "])
    XCTAssertEqual(NameFormatter(options: NameOptions(language: .english)).tags(for: s), ["Slack", "deploy"])
    XCTAssertEqual(NameFormatter(options: NameOptions()).tags(for: s), ["Slack", "エラー", "deploy"])
}
func testTagsCappedAtEight() {
    let s = NameSuggestion(slug: "a", slugLocalized: nil, keywords: (1...12).map { "k\($0)" })
    XCTAssertEqual(NameFormatter(options: NameOptions()).tags(for: s).count, 8)
}
```

- [ ] **Step 2: 失敗を確かめる** — Run: `cd SnapnameCore && swift test --filter NameFormatterTests` / Expected: FAIL
- [ ] **Step 3: `NameFormatter` を書く**
- [ ] **Step 4: 通ることを確かめる** — Expected: PASS
- [ ] **Step 5: Commit** — `git commit -m "feat(core): file name and tag formatting"`

---

### Task 4: 上書きしない付け替え

**Files:**
- Create: `SnapnameCore/Sources/SnapnameCore/Files/SafeRenamer.swift`
- Create: `SnapnameCore/Tests/SnapnameCoreTests/Support/TempDirectory.swift`（`final class TempDirectory { let url: URL; init(); func touch(_ name: String, contents: Data = Data("x".utf8)) -> URL; deinit で削除 }`）
- Test: `SnapnameCore/Tests/SnapnameCoreTests/SafeRenamerTests.swift`

**Interfaces:**
- Produces:
  - `public enum RenameError: Error, Equatable { case fileMissing; case exhausted; case system(Int32) }`
  - `public enum SafeRenamer { static func rename(_ source: URL, toBaseName base: String, pathExtension: String) throws -> URL }`
  - 同じフォルダの中で `renamex_np(src, dst, RENAME_EXCL)` を使う。`EEXIST` なら `{base}-2.{ext}`、`-3` … `-99` まで試し、尽きたら `.exhausted`。`ENOENT` は `.fileMissing`。それ以外の errno は `.system(errno)`
  - 新しい名前が今の名前と同じなら何もせずに `source` を返す

- [ ] **Step 1: 失敗するテストを書く**

```swift
func testRenameMovesFile() throws {
    let d = TempDirectory(); let src = d.touch("スクリーンショット 1.png")
    let out = try SafeRenamer.rename(src, toBaseName: "a-b", pathExtension: "png")
    XCTAssertEqual(out.lastPathComponent, "a-b.png")
    XCTAssertFalse(FileManager.default.fileExists(atPath: src.path))
}
func testRenameNeverOverwritesExisting() throws {
    let d = TempDirectory()
    let existing = d.touch("a-b.png", contents: Data("keep".utf8)); _ = d.touch("a-b-2.png")
    let out = try SafeRenamer.rename(d.touch("src.png"), toBaseName: "a-b", pathExtension: "png")
    XCTAssertEqual(out.lastPathComponent, "a-b-3.png")
    XCTAssertEqual(try Data(contentsOf: existing), Data("keep".utf8))
}
func testRenameMissingSourceThrows() {
    let d = TempDirectory()
    XCTAssertThrowsError(try SafeRenamer.rename(d.url.appendingPathComponent("nope.png"), toBaseName: "x", pathExtension: "png")) {
        XCTAssertEqual($0 as? RenameError, .fileMissing)
    }
}
func testRenameToSameNameIsNoop() throws {
    let d = TempDirectory(); let src = d.touch("x.png")
    XCTAssertEqual(try SafeRenamer.rename(src, toBaseName: "x", pathExtension: "png"), src)
}
```

- [ ] **Step 2: 失敗を確かめる** — Run: `swift test --filter SafeRenamerTests` / Expected: FAIL
- [ ] **Step 3: `SafeRenamer` を書く**（`import Darwin`）
- [ ] **Step 4: 通ることを確かめる** — Expected: PASS
- [ ] **Step 5: Commit** — `git commit -m "feat(core): exclusive rename with numeric suffixes"`

---

### Task 5: タグ・処理済みの印・スクショの判定

**Files:**
- Create: `Files/ExtendedAttributes.swift`, `Files/FileTagger.swift`, `Files/ScreenCaptureDetector.swift`（すべて `SnapnameCore/Sources/SnapnameCore/` の下）
- Test: `FileTaggerTests.swift`, `ScreenCaptureDetectorTests.swift`

**Interfaces:**
- Produces:
  - `public enum ExtendedAttributes { static func get(_ name: String, at: URL) -> Data?; static func set(_ name: String, _ value: Data, at: URL) throws; static func remove(_ name: String, at: URL) throws }`（`getxattr`/`setxattr`/`removexattr`。属性がないときの `remove` は成功扱い）
  - `public enum FileTagger { static func addTags(_: [String], to: URL) throws -> [String] /* 実際に足したタグ（既存は除く）*/; static func removeTags(_: [String], from: URL) throws; static func writeSpotlightKeywords(_: [String], to: URL) throws; static func isProcessed(_: URL) -> Bool; static func markProcessed(_: URL) throws; static func clearProcessed(_: URL) throws }`
  - タグは `URLResourceValues.tagNames`。Spotlight のキーワードは `com.apple.metadata:kMDItemKeywords` に `[String]` の binary plist
  - 処理済みの印は `party.yoriai.snapname.processed` に `"1"`
  - `public enum ScreenCaptureDetector { static func isScreenCapture(_ url: URL) -> Bool }`: 拡張属性 `com.apple.metadata:kMDItemIsScreenCapture` があり、binary plist の値が `true` なら真。ないときはファイル名が `^(スクリーンショット|Screenshot|画面収録|Screen Recording) \d{4}-\d{2}-\d{2}` に合い、拡張子が `png`/`jpg`/`jpeg`/`heic`/`tiff`/`pdf`/`mov` なら真

- [ ] **Step 1: 失敗するテストを書く**

```swift
func testAddTagsKeepsExistingAndReturnsAdded() throws {
    let d = TempDirectory(); var url = d.touch("a.png")
    var v = URLResourceValues(); v.tagNames = ["仕事"]; try url.setResourceValues(v)
    XCTAssertEqual(try FileTagger.addTags(["仕事", "slack"], to: url), ["slack"])
    XCTAssertEqual(Set(try url.resourceValues(forKeys: [.tagNamesKey]).tagNames ?? []), ["仕事", "slack"])
}
func testRemoveTagsLeavesOthers() throws { /* 仕事・slack から slack を外すと 仕事 だけ残る */ }
func testProcessedMarkRoundTrip() throws {
    let d = TempDirectory(); let url = d.touch("a.png")
    XCTAssertFalse(FileTagger.isProcessed(url)); try FileTagger.markProcessed(url)
    XCTAssertTrue(FileTagger.isProcessed(url)); try FileTagger.clearProcessed(url)
    XCTAssertFalse(FileTagger.isProcessed(url))
}
func testSpotlightKeywordsWrittenAsPlist() throws {
    let d = TempDirectory(); let url = d.touch("a.png")
    try FileTagger.writeSpotlightKeywords(["slack", "エラー"], to: url)
    let data = try XCTUnwrap(ExtendedAttributes.get("com.apple.metadata:kMDItemKeywords", at: url))
    XCTAssertEqual(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String], ["slack", "エラー"])
}
// ScreenCaptureDetectorTests
func testDetectsByAttribute() throws { /* "foo.png" に属性 true を書くと真 */ }
func testDetectsByNameJapanese() { XCTAssertTrue(ScreenCaptureDetector.isScreenCapture(TempDirectory().touch("スクリーンショット 2026-12-08 14.32.10.png"))) }
func testDetectsScreenRecordingName() { XCTAssertTrue(ScreenCaptureDetector.isScreenCapture(TempDirectory().touch("Screen Recording 2026-12-08 at 14.32.10.mov"))) }
func testRejectsOtherFiles() {
    XCTAssertFalse(ScreenCaptureDetector.isScreenCapture(TempDirectory().touch("invoice.pdf")))
    XCTAssertFalse(ScreenCaptureDetector.isScreenCapture(TempDirectory().touch("Screenshot 2026-12-08.txt")))
}
```

- [ ] **Step 2: 失敗を確かめる** — Run: `swift test --filter "FileTaggerTests|ScreenCaptureDetectorTests"` / Expected: FAIL
- [ ] **Step 3: 3 つの型を書く**
- [ ] **Step 4: 通ることを確かめる** — Expected: PASS
- [ ] **Step 5: 手で確かめる（Spotlight）** — 一時的なテストか `swift run` の小さなスクリプトで `~/Desktop` の画像にキーワードを書き、`mdimport <file>; mdls -name kMDItemKeywords <file>` に値が出るかを見る。出なければ `writeSpotlightKeywords` を残したまま、Plan 2 の呼び出し側で使わないことを `docs/adr/` のメモに書く（設計書 §7）。結果を Commit のメッセージに書く
- [ ] **Step 6: Commit** — `git commit -m "feat(core): tags, processed mark, screen capture detection"`

---

### Task 6: Vision での読み取りと LLM なしの名前

**Files:**
- Create: `Analysis/ImageAnalyzer.swift`, `Analysis/VideoFrames.swift`, `Generation/NameGenerator.swift`, `Generation/KeywordGenerator.swift`
- Create: `Tests/SnapnameCoreTests/Support/FixtureImage.swift`（`enum FixtureImage { static func png(lines: [String], in: TempDirectory, name: String) -> URL }`: 白地に黒の 48pt の文字を `CGContext` と `CTLine` で 1600×900 に描いて PNG に書く。`static func movie(lines:in:name:) async throws -> URL`: 同じ画像を 3 秒の H.264 の .mov にする（`AVAssetWriter`））
- Test: `VisionAnalyzerTests.swift`, `KeywordGeneratorTests.swift`

**Interfaces:**
- Consumes: `ImageAnalysis`, `NameSuggestion`, `Slug`
- Produces:
  - `public protocol ImageAnalyzer: Sendable { func analyze(fileAt url: URL) async throws -> ImageAnalysis }`（`appName` は常に `nil`。呼び出し側が埋める）
  - `public struct VisionAnalyzer: ImageAnalyzer { init(maxTextLength: Int = 2000, maxLabels: Int = 5, minLabelConfidence: Float = 0.3) }` — `RecognizeTextRequest`（`recognitionLanguages = [ja-JP, en-US]`、`.accurate`）と `ClassifyImageRequest`。拡張子が `mov`/`mp4` なら `VideoFrames.extract(from:)` の 3 枚を読み、文字は重複する行を除いてつなぎ、ラベルは信頼度の合計で上位を取る。読み取った文字は上から下の順に改行でつなぎ、`maxTextLength` で切る
  - `enum VideoFrames { static func extract(from: URL) async throws -> [CGImage] }` — 0 秒、長さの半分、長さ − 0.1 秒（`AVAssetImageGenerator`、`appliesPreferredTrackTransform = true`）
  - `public protocol NameGenerator: Sendable { var name: String { get }; func suggest(for analysis: ImageAnalysis, imageURL: URL) async throws -> NameSuggestion }`
  - `public struct KeywordGenerator: NameGenerator { name = "keywords" }` — 決して throw しない。手順:
    1. `recognizedText` から `NLTokenizer(.word)` で語を取り、英字の語（3 文字以上、ストップワード（`the and for with you this that from are was have not but all can` と `http https www com`）を除く）を出現回数の多い順・初出順に最大 4 個 → slug
    2. 英字の語が 0 個なら `labels` の先頭 2 個 → slug
    3. それも空なら `appName`、それもなければ `"screenshot"`（どの場合も slug は `Slug.ascii` を通した値。`Slug.ascii` で空になる候補は飛ばして次へ）
    4. keywords: `NLTagger(.lexicalClass)` で日本語の名詞（2 文字以上）を最大 4 個と、slug の語と、`labels` の先頭 2 個と、`appName`
    5. `slugLocalized`: 日本語の名詞があれば先頭 3 個を空白でつないだもの、なければ `nil`

- [ ] **Step 1: 失敗するテストを書く**

```swift
// VisionAnalyzerTests
func testRecognizesEnglishAndJapaneseText() async throws {
    let d = TempDirectory()
    let url = FixtureImage.png(lines: ["Deploy failed", "デプロイに失敗しました"], in: d, name: "s.png")
    let a = try await VisionAnalyzer().analyze(fileAt: url)
    XCTAssertTrue(a.recognizedText.localizedCaseInsensitiveContains("deploy failed"))
    XCTAssertTrue(a.recognizedText.contains("デプロイ"))
    XCTAssertNil(a.appName)
}
func testTruncatesText() async throws { /* maxTextLength: 10 で recognizedText.count <= 10 */ }
func testReadsMovieFrames() async throws {
    let d = TempDirectory()
    let url = try await FixtureImage.movie(lines: ["Recording Demo"], in: d, name: "r.mov")
    XCTAssertTrue(try await VisionAnalyzer().analyze(fileAt: url).recognizedText.localizedCaseInsensitiveContains("recording demo"))
}
// KeywordGeneratorTests
let img = URL(fileURLWithPath: "/dev/null")
func testFallbackUsesMostFrequentEnglishWords() async throws {
    let s = try await KeywordGenerator().suggest(for: .init(recognizedText: "Deploy error\nDeploy failed on main\nerror code 500", labels: [], appName: "Slack"), imageURL: img)
    XCTAssertEqual(s.slug, "deploy-error-failed-main")
    XCTAssertTrue(s.keywords.contains("Slack"))
}
func testFallbackUsesLabelsWhenNoText() async throws {
    let s = try await KeywordGenerator().suggest(for: .init(recognizedText: "", labels: ["mountain", "sky", "snow"], appName: nil), imageURL: img)
    XCTAssertEqual(s.slug, "mountain-sky")
}
func testFallbackJapaneseOnlyTextUsesAppNameAndLocalized() async throws {
    let s = try await KeywordGenerator().suggest(for: .init(recognizedText: "請求書の確認画面", labels: [], appName: "Safari"), imageURL: img)
    XCTAssertEqual(s.slug, "safari")
    XCTAssertTrue(s.keywords.contains("請求書"))
    XCTAssertNotNil(s.slugLocalized)
}
func testFallbackLastResortIsScreenshot() async throws {
    let s = try await KeywordGenerator().suggest(for: .init(recognizedText: "", labels: [], appName: nil), imageURL: img)
    XCTAssertEqual(s.slug, "screenshot")
}
```

- [ ] **Step 2: 失敗を確かめる** — Run: `swift test --filter "VisionAnalyzerTests|KeywordGeneratorTests"` / Expected: FAIL
- [ ] **Step 3: 4 つのファイルとテスト用の `FixtureImage` を書く**
- [ ] **Step 4: 通ることを確かめる** — Expected: PASS（Vision の日本語の読み取りが揺れて `デプロイ` が取れなければ、フォントを `Hiragino Sans` に固定し、文字を 64pt にする）
- [ ] **Step 5: Commit** — `git commit -m "feat(core): Vision analysis, video frames, keyword fallback"`

---

### Task 7: Ollama・Foundation Models・選ぶ順番

**Files:**
- Create: `Generation/Prompt.swift`, `Generation/OllamaGenerator.swift`, `Generation/FoundationModelsGenerator.swift`, `Generation/GeneratorChain.swift`
- Create: `Tests/SnapnameCoreTests/Support/StubURLProtocol.swift`（リクエストを記録し、決めた応答・遅延を返す `URLProtocol`）、`Support/MockGenerator.swift`（`struct MockGenerator: NameGenerator { name; result: Result<NameSuggestion, Error>; delay: Duration = .zero }`）
- Test: `OllamaGeneratorTests.swift`, `GeneratorChainTests.swift`

**Interfaces:**
- Consumes: `NameGenerator`, `KeywordGenerator`, `ImageAnalysis`, `NameSuggestion`, `Slug`
- Produces:
  - `enum Prompt { static func instructions: String; static func input(for: ImageAnalysis) -> String }` — 指示: 「スクショの中身を表す英語の短い名前（2〜6 語の kebab-case）、画面の主な言語での短い名前、日本語と英語を含む 3〜8 個の検索用キーワードを返す。固有名詞（アプリ名・サービス名）を優先し、日付や `screenshot` という語は入れない」。文面は作る人に任せる（設計書）
  - `public struct OllamaGenerator: NameGenerator { name = "ollama"; init(baseURL: URL = URL(string: "http://localhost:11434")!, model: String, sendImage: Bool = false, session: URLSession = .shared) }` — `POST {baseURL}/api/generate`、本文 `{"model", "system": Prompt.instructions, "prompt": Prompt.input, "stream": false, "format": <slug・slugLocalized・keywords の JSON Schema>, "images": [base64]（sendImage のときだけ。動画は渡さない）}`。応答の `response`（文字列）を `NameSuggestion` として decode。HTTP 200 以外・decode の失敗は `OllamaError.badResponse(Int)` / `.invalidJSON`
  - `public var isRemote: Bool` — host が `localhost`・`127.0.0.1`・`::1` 以外なら真（Plan 2 の設定画面が警告に使う）
  - `public struct FoundationModelsGenerator: NameGenerator { name = "apple"; static var isAvailable: Bool }` — `SystemLanguageModel.default.availability == .available`。`LanguageModelSession(instructions: Prompt.instructions)` で `respond(to:generating: GeneratedName.self)`。`@Generable struct GeneratedName { @Guide(description: "2-6 lowercase English words joined by hyphens") var slug: String; var slugLocalized: String; @Guide(.count(3...8)) var keywords: [String] }`
  - `public struct GeneratorChain: Sendable { init(generators: [any NameGenerator], fallback: KeywordGenerator = .init(), timeout: Duration = .seconds(4)); func suggest(for: ImageAnalysis, imageURL: URL) async -> (NameSuggestion, usedGenerator: String) }` — `generators` を順に試す。時間切れは `generators` 全体で 1 回の `timeout`（`withThrowingTaskGroup` で競争させる）。throw・時間切れ・`Slug.ascii(slug)` が空のどれでも次へ。最後に `fallback`。`slug` は `Slug.ascii` を通した値に置き換えて返す
  - `public enum Provider: String, Codable, Sendable, CaseIterable { case apple, ollama, keywords }` と `public struct ProviderSettings: Codable, Sendable, Equatable { var provider: Provider = .apple; var ollamaURL = URL(string: "http://localhost:11434")!; var ollamaModel = "qwen3:4b"; var ollamaSendImage = false; var timeoutSeconds: Double = 4 }`、`extension GeneratorChain { static func make(_ s: ProviderSettings) -> GeneratorChain }` — `.ollama` なら `[Ollama]`、`.apple` は `isAvailable` なら `[FoundationModels]`、でなければ `[]`、`.keywords` は `[]`

- [ ] **Step 1: 失敗するテストを書く**

```swift
// OllamaGeneratorTests（StubURLProtocol を使う URLSession を渡す）
func testOllamaSendsPromptWithoutImageByDefault() async throws {
    StubURLProtocol.respond(json: #"{"response":"{\"slug\":\"deploy-error\",\"slugLocalized\":\"デプロイ\",\"keywords\":[\"deploy\"]}"}"#)
    let s = try await OllamaGenerator(model: "m", session: .stubbed).suggest(for: .init(recognizedText: "Deploy error", labels: [], appName: nil), imageURL: pngURL)
    XCTAssertEqual(s.slug, "deploy-error")
    let body = try XCTUnwrap(StubURLProtocol.lastJSONBody)
    XCTAssertNil(body["images"]); XCTAssertEqual(body["stream"] as? Bool, false); XCTAssertNotNil(body["format"])
    XCTAssertEqual(StubURLProtocol.lastRequest?.url?.path, "/api/generate")
}
func testOllamaSendsImageWhenEnabled() async throws { /* sendImage: true → body["images"] が 1 個 */ }
func testOllamaRejectsNonJSONResponse() async { /* response が "hello" → .invalidJSON を throw */ }
func testOllamaIsRemote() {
    XCTAssertFalse(OllamaGenerator(model: "m").isRemote)
    XCTAssertTrue(OllamaGenerator(baseURL: URL(string: "http://192.168.0.5:11434")!, model: "m").isRemote)
}
// GeneratorChainTests
let a = ImageAnalysis(recognizedText: "Deploy error", labels: [], appName: "Slack")
func testChainUsesFirstSuccess() async {
    let (s, used) = await GeneratorChain(generators: [MockGenerator(name: "x", result: .success(.init(slug: "From X", slugLocalized: nil, keywords: [])))]).suggest(for: a, imageURL: img)
    XCTAssertEqual(s.slug, "from-x"); XCTAssertEqual(used, "x")
}
func testChainFallsBackOnError() async { /* .failure → used == "keywords" */ }
func testChainFallsBackOnTimeout() async {
    let start = ContinuousClock.now
    let (_, used) = await GeneratorChain(generators: [MockGenerator(name: "slow", result: .success(.init(slug: "late", slugLocalized: nil, keywords: [])), delay: .seconds(10))],
                                         timeout: .milliseconds(300)).suggest(for: a, imageURL: img)
    XCTAssertEqual(used, "keywords"); XCTAssertLessThan(ContinuousClock.now - start, .seconds(2))
}
func testChainSkipsEmptySlug() async { /* slug "🎉" → used == "keywords" */ }
func testMakeKeywordsProviderHasNoGenerators() { XCTAssertTrue(GeneratorChain.make(.init(provider: .keywords)).generators.isEmpty) }
func testFoundationModelsLive() async throws {
    try XCTSkipUnless(ProcessInfo.processInfo.environment["SNAPNAME_LIVE"] == "1" && FoundationModelsGenerator.isAvailable)
    let s = try await FoundationModelsGenerator().suggest(for: a, imageURL: img)
    XCTAssertFalse(Slug.ascii(s.slug).isEmpty)
}
```

- [ ] **Step 2: 失敗を確かめる** — Run: `swift test --filter "OllamaGeneratorTests|GeneratorChainTests"` / Expected: FAIL
- [ ] **Step 3: 4 つのファイルとテスト用の 2 つを書く**（`generators` は `public let` にする）
- [ ] **Step 4: 通ることを確かめる** — Expected: PASS（`testFoundationModelsLive` は SKIP）
- [ ] **Step 5: 実物で確かめる** — Run: `SNAPNAME_LIVE=1 swift test --filter testFoundationModelsLive` / Expected: Apple Intelligence がオンの Mac で PASS。Ollama が手元にあれば `ollama run qwen3:4b` を起こし、Task 10 の CLI で `--provider ollama` を試す（そこで確かめる）
- [ ] **Step 6: Commit** — `git commit -m "feat(core): Ollama and Foundation Models generators with timeout chain"`

---

### Task 8: 履歴と取り消し

**Files:**
- Create: `History/RenameRecord.swift`, `History/HistoryStore.swift`
- Test: `HistoryStoreTests.swift`

**Interfaces:**
- Consumes: `SafeRenamer`, `FileTagger`, `TempDirectory`
- Produces:
  - `public struct RenameRecord: Codable, Sendable, Equatable, Identifiable { var id: UUID; var originalURL: URL; var renamedURL: URL; var addedTags: [String]; var date: Date }`
  - `public enum UndoError: Error, Equatable { case renamedFileMissing; case originalNameTaken }`
  - `public actor HistoryStore { init(fileURL: URL, limit: Int = 20); func records() -> [RenameRecord] /* 新しい順 */; func append(_: RenameRecord) throws; func undo(id: UUID) throws -> URL; func replace(_ id: UUID, renamedURL: URL) throws /* 名前を編集したとき */ }`
  - 保存は `JSONEncoder`（`.iso8601`）で `fileURL` に atomic に書く。ファイルが壊れていたら空の履歴として読み、上書きで直す
  - `undo`: `renamedURL` にファイルがなければ `.renamedFileMissing`（履歴からは消す）。元の名前に別のファイルがあれば `.originalNameTaken`（履歴は残す）。戻すのは `renamex_np` の `RENAME_EXCL`（`SafeRenamer` に `static func renameExact(_ src: URL, to dst: URL) throws` を足す）。戻したら `addedTags` を外し、処理済みの印を消し、履歴から消す

- [ ] **Step 1: 失敗するテストを書く**

```swift
func testAppendKeepsNewestTwenty() async throws {
    let d = TempDirectory(); let h = HistoryStore(fileURL: d.url.appendingPathComponent("h.json"))
    for i in 0..<25 { try await h.append(.init(id: UUID(), originalURL: d.url.appendingPathComponent("\(i)"), renamedURL: d.url.appendingPathComponent("r\(i)"), addedTags: [], date: Date(timeIntervalSince1970: Double(i)))) }
    let r = await h.records(); XCTAssertEqual(r.count, 20); XCTAssertEqual(r.first?.originalURL.lastPathComponent, "24")
}
func testPersistsAcrossInstances() async throws { /* 書いて新しい HistoryStore で読むと同じ */ }
func testCorruptFileReadsAsEmpty() async throws { /* "not json" を書いておくと records() が空 */ }
func testUndoRestoresNameAndRemovesTags() async throws {
    let d = TempDirectory(); let orig = d.touch("スクリーンショット 1.png")
    let renamed = try SafeRenamer.rename(orig, toBaseName: "x", pathExtension: "png")
    _ = try FileTagger.addTags(["slack"], to: renamed); try FileTagger.markProcessed(renamed)
    let h = HistoryStore(fileURL: d.url.appendingPathComponent("h.json"))
    let rec = RenameRecord(id: UUID(), originalURL: orig, renamedURL: renamed, addedTags: ["slack"], date: .now)
    try await h.append(rec)
    let back = try await h.undo(id: rec.id)
    XCTAssertEqual(back.lastPathComponent, "スクリーンショット 1.png")
    XCTAssertEqual(try back.resourceValues(forKeys: [.tagNamesKey]).tagNames ?? [], [])
    XCTAssertFalse(FileTagger.isProcessed(back)); XCTAssertTrue(await h.records().isEmpty)
}
func testUndoWhenOriginalNameTakenKeepsRecord() async throws { /* 元の名前に別ファイル → .originalNameTaken、records().count == 1、どちらのファイルも残る */ }
func testUndoWhenRenamedFileGoneDropsRecord() async throws { /* renamed を消す → .renamedFileMissing、records() 空 */ }
```

- [ ] **Step 2: 失敗を確かめる** — Run: `swift test --filter HistoryStoreTests` / Expected: FAIL
- [ ] **Step 3: 2 つのファイルと `SafeRenamer.renameExact` を書く**
- [ ] **Step 4: 通ることを確かめる** — Expected: PASS
- [ ] **Step 5: Commit** — `git commit -m "feat(core): rename history with undo"`

---

### Task 9: 全体の流れ（Snapnamer）

**Files:**
- Create: `SnapnameCore/Sources/SnapnameCore/Snapnamer.swift`
- Test: `SnapnamerTests.swift`

**Interfaces:**
- Consumes: Task 1〜8 のすべて
- Produces:
  - `public struct NamePlan: Sendable, Equatable { var fileName: String; var baseName: String; var pathExtension: String; var tags: [String]; var usedGenerator: String }`
  - `public enum SnapnameError: Error, Equatable { case fileMissing; case alreadyProcessed; case noName }`
  - `public struct Snapnamer: Sendable { init(analyzer: any ImageAnalyzer = VisionAnalyzer(), chain: GeneratorChain, options: NameOptions, timeZone: TimeZone = .current, writeSpotlightKeywords: Bool = true) }`
  - `func plan(fileAt: URL, appName: String?, capturedAt: Date? = nil) async throws -> NamePlan` — ファイルがなければ `.fileMissing`。`capturedAt` が `nil` ならファイルの作成日時。読み取り → `appName` を埋める → 鎖 → `NameFormatter`。`baseName` が `nil` なら `KeywordGenerator` の結果でもう一度、それでも `nil` なら `.noName`
  - `func process(fileAt: URL, appName: String?, capturedAt: Date? = nil, force: Bool = false) async throws -> RenameRecord` — 処理済みなら（`force` でなければ）`.alreadyProcessed`。`plan` の後、付け替える直前にもう一度ファイルがあるかと処理済みかを確かめる。`SafeRenamer.rename` → `FileTagger.addTags` → （`writeSpotlightKeywords` なら）`writeSpotlightKeywords` → `markProcessed` の順。タグの書き込みが失敗しても付け替えは戻さない（名前が主、タグは従）。`RenameError.fileMissing` は `SnapnameError.fileMissing` に変える

- [ ] **Step 1: 失敗するテストを書く**（解析は `struct StubAnalyzer: ImageAnalyzer`、鎖は `MockGenerator`、日時は固定）

```swift
func testProcessRenamesTagsAndMarks() async throws {
    let d = TempDirectory(); let src = d.touch("スクリーンショット 2026-12-08 14.32.10.png")
    let rec = try await snapnamer(slug: "slack-deploy-error", keywords: ["slack", "エラー"]).process(fileAt: src, appName: "Slack", capturedAt: date)
    XCTAssertEqual(rec.renamedURL.lastPathComponent, "2026-12-08_1432_slack-deploy-error.png")
    XCTAssertEqual(rec.addedTags, ["slack", "エラー"])
    XCTAssertTrue(FileTagger.isProcessed(rec.renamedURL)); XCTAssertEqual(rec.originalURL, src)
}
func testProcessSkipsAlreadyProcessed() async throws { /* markProcessed 済み → .alreadyProcessed、名前は変わらない */ }
func testProcessSkipsVanishedFile() async throws {
    let d = TempDirectory(); let src = d.touch("a.png")
    let analyzer = StubAnalyzer(onAnalyze: { try? FileManager.default.removeItem(at: src) }) // 読み取りの最中に消える
    await XCTAssertThrowsErrorAsync(try await Snapnamer(analyzer: analyzer, chain: chain, options: .init(), timeZone: tokyo).process(fileAt: src, appName: nil, capturedAt: date)) {
        XCTAssertEqual($0 as? SnapnameError, .fileMissing)
    }
    XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: d.url.path), [])
}
func testProcessFallsBackWhenGeneratorGivesEmpty() async throws { /* MockGenerator slug "" + 解析の文字 "Invoice total" → 名前に invoice-total が入る */ }
func testPlanDoesNotTouchFile() async throws { /* plan の後も元の名前のまま、印もない */ }
```

（`XCTAssertThrowsErrorAsync` はテスト用の小さな補助関数として `Support/` に置く）

- [ ] **Step 2: 失敗を確かめる** — Run: `swift test --filter SnapnamerTests` / Expected: FAIL
- [ ] **Step 3: `Snapnamer` を書く**
- [ ] **Step 4: すべてのテストが通ることを確かめる** — Run: `make test` / Expected: PASS（live は SKIP）
- [ ] **Step 5: Commit** — `git commit -m "feat(core): end-to-end Snapnamer pipeline"`

---

### Task 10: CLI `snapname`

**Files:**
- Create: `snapname-cli/Package.swift`（swift-tools-version 6.2、`platforms: [.macOS(.v26)]`、依存 `.package(path: "../SnapnameCore")` と `swift-argument-parser` `from: "1.5.0"`、実行ターゲット `snapname`、テストターゲット `snapnameTests`）
- Create: `snapname-cli/Sources/snapname/SnapnameCommand.swift`
- Test: `snapname-cli/Tests/snapnameTests/CLIOptionsTests.swift`
- Modify: `README.md`（CLI の使い方を足す）

**Interfaces:**
- Consumes: `Snapnamer`, `GeneratorChain.make`, `ProviderSettings`, `NameOptions`, `NamePlan`, `RenameRecord`
- Produces:
  - `@main struct SnapnameCommand: AsyncParsableCommand`（`commandName: "snapname"`、サブコマンド `Rename`・`Suggest`）
  - 共通の `struct CommonOptions: ParsableArguments { --provider apple|ollama|keywords（既定 apple）; --lang english|localized|bilingual（既定 bilingual）; --ollama-url; --model; --send-image; --no-timestamp; --max-length <Int>（既定 60）; --timeout <Double>（既定 4） ; func providerSettings() -> ProviderSettings; func nameOptions() -> NameOptions }`
  - `snapname suggest <file> [--json]`: `plan` を出す。普通は `fileName` を 1 行、`--json` は `{"fileName","tags","usedGenerator"}`
  - `snapname rename <file>... [--force] [--dry-run]`: ファイルごとに `process`（`appName` は `nil`）し、`元の名前 -> 新しい名前` を 1 行ずつ。`--dry-run` は `plan` だけ。失敗したファイルは stderr に理由を出して続け、1 つでも失敗したら終了コード 1
  - CLI は手で指定されたファイルを扱うので、`ScreenCaptureDetector` では絞らない
  - App Group の設定の読み出しは Plan 2 で足す

- [ ] **Step 1: 失敗するテストを書く**

```swift
func testDefaultsMapToSpecDefaults() throws {
    let o = try CommonOptions.parse([])
    XCTAssertEqual(o.providerSettings(), ProviderSettings())
    XCTAssertEqual(o.nameOptions(), NameOptions())
}
func testFlagsMapToSettings() throws {
    let o = try CommonOptions.parse(["--provider", "ollama", "--model", "llava", "--send-image", "--lang", "english", "--no-timestamp", "--max-length", "40"])
    XCTAssertEqual(o.providerSettings().provider, .ollama); XCTAssertEqual(o.providerSettings().ollamaModel, "llava")
    XCTAssertTrue(o.providerSettings().ollamaSendImage)
    XCTAssertEqual(o.nameOptions(), NameOptions(language: .english, includeTimestamp: false, maxLength: 40))
}
func testRejectsUnknownProvider() { XCTAssertThrowsError(try CommonOptions.parse(["--provider", "openai"])) }
```

- [ ] **Step 2: 失敗を確かめる** — Run: `cd snapname-cli && swift test` / Expected: FAIL
- [ ] **Step 3: `SnapnameCommand.swift` を書く**（`Provider` と `NameLanguage` を `ExpressibleByArgument` にする）
- [ ] **Step 4: 通ることを確かめる** — Run: `cd snapname-cli && swift test` / Expected: PASS
- [ ] **Step 5: 実物で確かめる**

```bash
cd snapname-cli && swift build -c release
screencapture -x /private/tmp/claude-501/s/866348333185/scratchpad/"スクリーンショット 2026-12-08 14.32.10.png"
.build/release/snapname suggest --json /private/tmp/claude-501/s/866348333185/scratchpad/"スクリーンショット 2026-12-08 14.32.10.png"
.build/release/snapname suggest --provider keywords /private/tmp/claude-501/s/866348333185/scratchpad/*.png
.build/release/snapname rename /private/tmp/claude-501/s/866348333185/scratchpad/*.png && ls /private/tmp/claude-501/s/866348333185/scratchpad
```

Expected: `suggest --json` が `2026-12-08_1432_...png` の形の `fileName` と `usedGenerator: "apple"`（Apple Intelligence がオフなら `"keywords"`）を出す。`rename` の後にフォルダの名前が変わり、`mdls -name kMDItemUserTags` にタグが出る。撮ってから名前が変わるまでの時間を `time` で測り、5 秒を超えたら原因（読み取りか LLM か）を記録して報告する
- [ ] **Step 6: Commit** — `git add -A && git commit -m "feat(cli): snapname rename and suggest commands"`

---

## この後の計画

- **Plan 2: メニューバーのアプリ** — `project.yml`、FSEvents での監視（監視を始めた後のファイルだけ・書き込みの完了待ち）、最前面のアプリの記録（直近 30 秒）、通知の「元に戻す」「名前を編集」、履歴のメニュー、設定画面と初回の案内、App Group の設定（CLI も読む）、2 つの版の同時起動の防止、「未処理のスクショに名前を付ける…」
- **Plan 3: 配布** — App Store 版・直接配布版の xcconfig と署名、公証、Sparkle 2（サンドボックスの XPC）、GitHub Releases、`scripts/install.sh`、Homebrew Cask、App Store の申請の手順
