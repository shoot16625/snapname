# snapname Plan 2: メニューバーのアプリ 実装計画

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** スクショが保存されると自動で名前とタグを付け、通知から「元に戻す」「名前を編集」ができるメニューバーのアプリ `Snapname.app` を作る。Plan 1 で後回しにした中心部分の直しも、アプリがそれに頼る前に済ませる。

**Architecture:** 判断を含む処理（監視の対象かどうか、書き込みの終わり、最前面のアプリの記録、FSEvents、処理の流れ、設定の読み書き）は `SnapnameCore` に置いて `swift test` で確かめる。アプリ（`Snapname/`）は SwiftUI の `MenuBarExtra` と、通知・フォルダのアクセス権・設定画面・初回の案内だけを持つ薄い層にする。Xcode のプロジェクトは `project.yml`（XcodeGen）から作る。

**Tech Stack:** Swift 6.2 以上（手元 6.4 / Xcode 27.2）、macOS 26 以上、SwiftUI（`MenuBarExtra`・`Settings`）、CoreServices（FSEvents）、UserNotifications、ServiceManagement（`SMAppService`）、FoundationModels、XcodeGen 2.46、XCTest。

**Spec:** `docs/superpowers/specs/2026-12-08-snapname-design.md`（§3、§4 の最前面のアプリ、§8、§9、§10 の設定の共有）。Plan 1 から持ち越した項目: `docs/superpowers/plans/2026-12-08-plan2-carryover.md`。

**この計画の範囲:** アプリと、それが頼る中心部分の直し、CLI が共有の設定を読むところまで。署名（yoriaistudio のチーム。ID は Local.xcconfig / 環境変数で渡す）・App Store 版と直接配布版の出し分け・公証・Sparkle・install.sh・Homebrew・ADR は Plan 3。

**この計画で決めたこと（設計書と違う点）:**
- Team ID と App Group の ID はリポジトリに書かず、環境変数 `SNAPNAME_TEAM_ID` と `SNAPNAME_APP_GROUP_ID` で入れる（OSS なので、fork した人が自分の値でビルドできるように）。`Config/Local.xcconfig`（git に入れない）に書いてもよい。どちらもなければ、署名はその場の署名（`CODE_SIGN_IDENTITY = -`）、App Group なしでビルドでき、設定はアプリの中だけに置く。設計書の「Team ID は `Config/Base.xcconfig` にコミットしてよい」はこれで置き換える
- 配布用の App Group の ID は Team ID を前に付ける形（例 `<TEAM_ID>.party.yoriai.snapname`）を勧める。`group.` で始まる形は macOS では provisioning profile が要り、profile を埋め込めない CLI からは読めないため。App Group の権限（entitlement）と実際の共有の確認は、正しい署名ができる Plan 3 で入れる。この Mac には yoriaistudio のチーム（ID は Local.xcconfig / 環境変数で渡す）の証明書がないので、Plan 2 のビルドは環境変数なし（その場の署名）で確かめる
- 設定の共有は UserDefaults ではなく、App Group のフォルダに置く `settings.json` にする（CLI がファイルとして読めるようにするため）。App Group のフォルダが使えないとき、アプリは自分の Application Support に置き、CLI は既定値を使う
- 同じ Mac で App Store 版と直接配布版が両方動いているかは、App Group の印ではなく `NSRunningApplication` でもう一方の bundle ID を探して判定する（App Group なしでもサンドボックスの中で動くため）
- 「元に戻す」をしたファイルには処理済みの印を残す（印を外すと、監視が元の名前のファイルをまた処理してしまうため）

## Global Constraints

- 対象 OS は macOS 26 以上（`platforms: [.macOS(.v26)]`、`deploymentTarget: macOS: "26.0"`）。Swift 6 の strict concurrency でビルドし、警告を出さない
- 依存は MIT と両立するライセンスだけ。この計画では新しい依存を足さない
- 画像を端末の外に送らない。Ollama に画像を渡すのは `ollamaSendImage == true` のときだけ（既定 false）。localhost 以外の Ollama の URL には「画面の内容が外に送られます」と表示する
- 処理するのは、監視を始めた後にできたファイルだけ。起動時・再開時に既にあるファイルは、利用者がメニューから頼んだとき（件数を見せて確認したあと）だけ処理する
- スクショではないファイルの名前は変えない。上書きは決してしない（`SafeRenamer` だけで名前を変える）
- 名前の変更は 5 秒以内が目標（ファイルの書き込みが終わってから数える）
- bundle ID は `party.yoriai.snapname`。もう一方の版の bundle ID は `party.yoriai.snapname.direct`（Info.plist の `SnapnameOtherEditionBundleID` に xcconfig から入れる）
- アプリのサンドボックスの権限: `com.apple.security.app-sandbox`、`com.apple.security.files.user-selected.read-write`、`com.apple.security.files.bookmarks.app-scope`、`com.apple.security.network.client`
- メニューバーだけに出す（`LSUIElement = YES`）。履歴は 20 件
- `.xcodeproj` はコミットしない
- Team ID・App Group の ID・証明書・鍵はコミットしない。Team ID と App Group の ID は環境変数 `SNAPNAME_TEAM_ID`・`SNAPNAME_APP_GROUP_ID`（か、git に入れない `Config/Local.xcconfig`）から入れる。コードと Package にも ID を書かない（テストでは架空の ID を使う）

## Review Focus

1. **名前を変えた直後のファイルを監視がまた拾う**（FSEvents は新しい名前でも知らせる）→ 処理済みの印で飛ばし、二度処理しない（Task 6 の `testRenamedFileIsNotProcessedAgain`）
2. **「元に戻す」で元の名前に戻ったファイル** → また処理しない（Task 2 の `testUndoKeepsProcessedMark`、Task 6 の `testUndoneFileIsNotProcessedAgain`）
3. **起動時に既にあるスクショ・監視を一時停止していた間のスクショ** → 触らない（Task 6 の `testExistingFilesAreIgnored`、`testPausedEventsAreDropped`）
4. **書き込みの途中のファイル・すぐ消えるファイル**（大きな画面収録、利用者がすぐゴミ箱へ）→ 書き終わるまで待ち、消えたら何もしない（Task 4 の `testWaitsUntilSizeIsStable`、Task 6 の `testVanishedFileIsSkipped`）
5. **元の名前の場所に別のファイルができた・名前を変えたファイルが別物に入れ替わった** → 取り消しは何もせず理由を返す（Task 2 の `testUndoRefusesDifferentFile`、既存の `originalNameTaken`）

---

## ファイルの構成

```
snapname/
  project.yml                                  # XcodeGen（Task 7）
  Config/Base.xcconfig Debug.xcconfig Release.xcconfig
  Snapname/
    SnapnameApp.swift                          # @main、MenuBarExtra、Settings、起動時の準備
    AppModel.swift                             # 監視・履歴・設定をまとめる @MainActor の状態
    Info.plist  Snapname.entitlements
    Access/FolderAccess.swift                  # security-scoped bookmark
    Access/EditionCheck.swift                  # もう一方の版が動いているか
    Notify/Notifier.swift                      # 通知と「元に戻す」「名前を編集」
    Views/MenuContent.swift                    # メニューの中身
    Views/SettingsView.swift
    Views/OnboardingView.swift
    Support/Warmup.swift                       # 起動時にモデルと Vision を温める
    Support/FrontmostAppObserver.swift         # NSWorkspace → FrontmostAppTimeline
  SnapnameCore/Sources/SnapnameCore/
    Files/ScreenCaptureDetector.swift          # 変更（Task 1）
    Files/FileTagger.swift                     # 変更（Task 1, 2）
    Naming/NameFormatter.swift                 # 変更（Task 1: タグの整形）
    Generation/GeneratorChain.swift            # 変更（Task 1: 時間切れの上限）
    History/RenameRecord.swift HistoryStore.swift   # 変更（Task 2）
    Snapnamer.swift                            # 変更（Task 1, 2）
    Settings/SnapnameSettings.swift            # 新規（Task 3）
    Settings/SettingsStore.swift               # 新規（Task 3）
    Watching/CaptureFilter.swift               # 新規（Task 4）
    Watching/WriteCompletion.swift             # 新規（Task 4）
    Watching/FrontmostAppTimeline.swift        # 新規（Task 4）
    Watching/FolderWatcher.swift               # 新規（Task 5: FSEvents）
    Watching/WatchPipeline.swift               # 新規（Task 6）
  snapname-cli/Sources/snapname/SnapnameCommand.swift   # 変更（Task 3: 共有の設定を読む）
  Makefile                                     # app を足す（Task 7）
```

---

### Task 1: 中心部分の直し（判定・タグ・時間切れ・警告）

**Files:**
- Modify: `Files/ScreenCaptureDetector.swift`、`Files/FileTagger.swift`、`Naming/NameFormatter.swift`、`Generation/GeneratorChain.swift`、`History/RenameRecord.swift`、`Snapnamer.swift`
- Test: `ScreenCaptureDetectorTests.swift`、`FileTaggerTests.swift`、`NameFormatterTests.swift`、`GeneratorChainTests.swift`、`SnapnamerTests.swift`、新規 `EndToEndTests.swift`

**Interfaces:**
- Produces:
  - `ScreenCaptureDetector.isScreenCapture(_:)`: 拡張属性があればその値だけで決める（`false` なら名前を見ずに `false`）。ないときだけ名前で判定する
  - `FileTagger.addTags`: 既にあるタグと大文字小文字を区別せずに比べ、同じものは足さない
  - `NameFormatter.tags(...)`: 各タグから制御文字（改行を含む）を除き、40 文字で切る。空になったタグは捨てる
  - `GeneratorChain.make`: `timeoutSeconds` を `(0, 120]` に収める（有限でない・0 以下は 4、120 より大きいものは 120）
  - `public enum SnapnameWarning: String, Codable, Sendable { case tagsFailed, keywordsFailed, markFailed }`
  - `RenameRecord.warnings: [SnapnameWarning]`（既定 `[]`。JSON には保存しない。`CodingKeys` から外す）。`Snapnamer.process` は `try?` で飲み込んでいた失敗をここに入れる

- [ ] **Step 1: 失敗するテストを書く**

```swift
func testExplicitFalseAttributeWins() throws {          // ScreenCaptureDetectorTests
    let url = try dir.file("スクリーンショット 2026-12-08 14.32.10.png")
    try ExtendedAttributes.set(plist(false), "com.apple.metadata:kMDItemIsScreenCapture", at: url)
    XCTAssertFalse(ScreenCaptureDetector.isScreenCapture(url))
}
func testAddTagsIgnoresCase() throws {                  // FileTaggerTests
    _ = try FileTagger.addTags(["Slack"], to: file)
    XCTAssertEqual(try FileTagger.addTags(["slack", "error"], to: file), ["error"])
}
func testTagsDropControlCharactersAndCapLength() {      // NameFormatterTests
    let tags = formatter.tags(for: NameSuggestion(slug: "a", keywords: ["a\nb", String(repeating: "x", count: 200), "\u{7}"]))
    XCTAssertEqual(tags, ["ab", String(repeating: "x", count: 40)])
}
func testHugeTimeoutIsCapped() async {                  // GeneratorChainTests: 1e30 でも落ちずに語の抽出に落ちる
    var s = ProviderSettings(provider: .keywords); s.timeoutSeconds = 1e30
    let (n, used) = await GeneratorChain.make(s).suggest(for: analysis, imageURL: url)
    XCTAssertFalse(n.slug.isEmpty); XCTAssertEqual(used, "keywords")
}
func testProcessReportsTagFailureAsWarning() async throws   // SnapnamerTests: 読み取り専用のフォルダではなく、タグが書けない状況を作る（例: ファイルを chflags uchg にする）。rename は成功し、warnings に .tagsFailed が入る
func testVisionToNameEndToEnd() async throws            // EndToEndTests: FixtureImage（"Slack deploy error" を描いた画像）→ 本物の VisionAnalyzer → GeneratorChain(generators: []) → process → 名前に "slack" か "deploy" を含み、タグがある
```

（`testProcessReportsTagFailureAsWarning` で、タグだけが失敗する状況を作れなければ、`FileTagger` の失敗を差し込めるようにはせず、そのテストは書かずに報告で理由を書く）

- [ ] **Step 2: 失敗を確かめる** — Run: `make test` / Expected: 上の新しいテストが FAIL
- [ ] **Step 3: 実装する**（Interfaces のとおり）
- [ ] **Step 4: 通ることを確かめる** — Run: `make test` と `cd snapname-cli && swift test` / Expected: PASS、警告なし
- [ ] **Step 5: Commit** — `git commit -m "fix(core): explicit screen-capture attribute, tag hygiene, timeout cap, warnings"`

---

### Task 2: 取り消しと名前の編集を安全にする

**Files:**
- Modify: `History/RenameRecord.swift`、`History/HistoryStore.swift`、`Files/FileTagger.swift`、`Snapnamer.swift`
- Test: `HistoryStoreTests.swift`、`FileTaggerTests.swift`、`SnapnamerTests.swift`

**Interfaces:**
- Produces:
  - `RenameRecord.fileID: UInt64?`（`URLResourceValues.fileIdentifier`）、`RenameRecord.addedKeywords: [String]?`。どちらも省略できる（古い JSON も読める）。`init` に既定値 `nil` で足す
  - `FileTagger.writeSpotlightKeywords(_:to:) -> [String]`（`@discardableResult`。新しく足した語だけ返す）、`FileTagger.removeSpotlightKeywords(_:from:) throws`（大文字小文字を区別せずに除く。全部なくなったら拡張属性を消す）
  - `Snapnamer.process` は `fileID` と `addedKeywords` を記録に入れる
  - `UndoError.fileChanged`（新規）: `renamedURL` のファイルの `fileIdentifier` が記録と違う
  - `HistoryStore.undo(id:)`: 名前を戻す前に `fileID` を比べ、違えば `.fileChanged` を投げて何もしない（`fileID` が `nil` の古い記録は比べない）。戻したあと、足したタグと Spotlight のキーワードを外す。**処理済みの印は外さない**
  - `HistoryStore.rename(id: UUID, toBaseName: String) throws -> URL`: 「名前を編集」。入力を `Slug.localized` で整え、空なら `RenameError.invalidName`。`fileID` を比べ（違えば `UndoError.fileChanged`）、`SafeRenamer.rename(_:toBaseName:pathExtension:)` で変え、記録の `renamedURL` を更新して返す

- [ ] **Step 1: 失敗するテストを書く**

```swift
func testUndoRefusesDifferentFile() async throws {
    // 記録のあと renamed を消し、同じ名前で別のファイルを作る → .fileChanged、どちらのファイルもそのまま
}
func testUndoKeepsProcessedMark() async throws { /* undo 後の元の名前のファイルで FileTagger.isProcessed == true */ }
func testUndoRemovesAddedKeywordsOnly() async throws {
    // 先に ["Invoice"] がある → process で ["slack"] を足す → undo → キーワードは ["Invoice"]
}
func testRenameEditsNameAndUpdatesRecord() async throws {
    // rename(id:, toBaseName: "deploy failed") → "deploy-failed.png"、records().first?.renamedURL がそれ
}
func testRenameRejectsEmptyName() async throws { /* "///" → RenameError.invalidName、ファイルはそのまま */ }
func testOldRecordWithoutNewFieldsDecodes() throws { /* fileID と addedKeywords のない JSON を読める */ }
```

- [ ] **Step 2: 失敗を確かめる** — Run: `make test` / Expected: FAIL
- [ ] **Step 3: 実装する**
- [ ] **Step 4: 通ることを確かめる** — Run: `make test`、`cd snapname-cli && swift test` / Expected: PASS
- [ ] **Step 5: Commit** — `git commit -m "fix(core): identity-checked undo, keyword removal, name editing"`

---

### Task 3: 共有の設定（アプリと CLI）

**Files:**
- Create: `Settings/SnapnameSettings.swift`、`Settings/SettingsStore.swift`
- Modify: `snapname-cli/Sources/snapname/SnapnameCommand.swift`
- Test: `SettingsStoreTests.swift`、`snapname-cli/Tests/snapnameTests/CLIOptionsTests.swift`

**Interfaces:**
- Produces:
  - `public struct SnapnameSettings: Codable, Sendable, Equatable { var provider: ProviderSettings = .init(); var naming: NameOptions = .init(); var includeScreenRecordings = false }`。`init(from:)` は項目ごとに読み、読めない・ない項目は既定値にする（一部が壊れた JSON でも残りは使う）
  - `public struct SettingsStore: Sendable { init(fileURL: URL); func load() -> SnapnameSettings; func save(_: SnapnameSettings) throws }`。`load` はファイルがない・壊れているとき既定値。`save` は親フォルダを作り、atomic に書く
  - `public enum SettingsLocation`:
    - `static let infoPlistKey = "SnapnameAppGroupID"`、`static let environmentKey = "SNAPNAME_APP_GROUP_ID"`
    - `static func sharedFileURL(home: URL, appGroupID: String) -> URL` → `<home>/Library/Group Containers/<appGroupID>/settings.json`
    - `static func appGroupID(infoDictionary: [String: Any]?) -> String?`: `SnapnameAppGroupID` の値。空、または展開されていない `$(` を含むなら nil
    - `static func appGroupIDForCLI(environment: [String: String], executableURL: URL) -> String?`: 1. 環境変数 `SNAPNAME_APP_GROUP_ID`（空でなければ）、2. 実行ファイルのシンボリックリンクを解決し、上にたどって最初の `*.app/Contents/Info.plist` の `SnapnameAppGroupID`（Plan 3 で CLI をアプリに同梱するため）、3. nil
  - CLI: `appGroupIDForCLI(environment: ProcessInfo.processInfo.environment, executableURL: Bundle.main.executableURL!)` が nil でなければ `SettingsStore(fileURL: SettingsLocation.sharedFileURL(home: FileManager.default.homeDirectoryForCurrentUser, appGroupID:)).load()`、nil なら `SnapnameSettings()` を土台にし、指定されたオプションだけで上書きする。そのため `CommonOptions` の各 `@Option` は Optional（`var provider: Provider?` など）にし、`--send-image` と `--no-timestamp` は指定されたときだけ上書きする。`validate()` は指定された値だけ確かめる
  - CLI の上書きの関数は、テストできるように `CommonOptions.resolve(base: SnapnameSettings) -> SnapnameSettings` にする

- [ ] **Step 1: 失敗するテストを書く**

```swift
func testMissingFileLoadsDefaults()     { XCTAssertEqual(SettingsStore(fileURL: dir.url("none.json")).load(), SnapnameSettings()) }
func testRoundTrip() throws             { /* provider .ollama、language .english、includeScreenRecordings true を save → load で同じ */ }
func testPartlyBrokenFileKeepsGoodParts() throws {
    // {"provider": 42, "naming": {"language":"english","includeTimestamp":true,"timestampFormat":"yyyy","maxLength":40}} → provider は既定、naming は english
}
func testSharedFileURL() { XCTAssertEqual(SettingsLocation.sharedFileURL(home: URL(fileURLWithPath: "/Users/a"), appGroupID: "TEAM123.example.app").path,
    "/Users/a/Library/Group Containers/TEAM123.example.app/settings.json") }
func testAppGroupIDIgnoresUnexpandedOrEmpty() {
    XCTAssertNil(SettingsLocation.appGroupID(infoDictionary: ["SnapnameAppGroupID": "$(SNAPNAME_APP_GROUP_ID)"]))
    XCTAssertNil(SettingsLocation.appGroupID(infoDictionary: ["SnapnameAppGroupID": ""]))
    XCTAssertEqual(SettingsLocation.appGroupID(infoDictionary: ["SnapnameAppGroupID": "TEAM123.example.app"]), "TEAM123.example.app")
}
func testCLIPrefersEnvironmentThenBundledApp() throws {
    // 一時フォルダに Fake.app/Contents/Info.plist（SnapnameAppGroupID = "TEAM123.from.plist"）と Fake.app/Contents/MacOS/snapname を作り、
    // 別の場所からその実行ファイルへのシンボリックリンクを張る
    XCTAssertEqual(SettingsLocation.appGroupIDForCLI(environment: ["SNAPNAME_APP_GROUP_ID": "TEAM123.from.env"], executableURL: link), "TEAM123.from.env")
    XCTAssertEqual(SettingsLocation.appGroupIDForCLI(environment: [:], executableURL: link), "TEAM123.from.plist")
    XCTAssertNil(SettingsLocation.appGroupIDForCLI(environment: [:], executableURL: dir.url("plain/snapname")))
}
// CLIOptionsTests
func testFlagsOverrideOnlyWhatIsGiven() throws {
    var base = SnapnameSettings(); base.provider.provider = .ollama; base.naming.language = .english
    let o = try CommonOptions.parse(["--lang", "localized"])
    let r = o.resolve(base: base)
    XCTAssertEqual(r.provider.provider, .ollama); XCTAssertEqual(r.naming.language, .localized)
}
```

- [ ] **Step 2: 失敗を確かめる** — Run: `make test`、`cd snapname-cli && swift test` / Expected: FAIL
- [ ] **Step 3: 実装する**（Plan 1 の CLI のテストは、既定値の比べ方を `resolve(base: SnapnameSettings())` に合わせて直す）
- [ ] **Step 4: 通ることを確かめる** — Expected: 両方 PASS
- [ ] **Step 5: Commit** — `git commit -m "feat: shared settings file for the app and the CLI"`

---

### Task 4: 監視の判断（対象・書き込みの終わり・最前面のアプリ）

**Files:**
- Create: `Watching/CaptureFilter.swift`、`Watching/WriteCompletion.swift`、`Watching/FrontmostAppTimeline.swift`
- Test: `CaptureFilterTests.swift`、`WriteCompletionTests.swift`、`FrontmostAppTimelineTests.swift`

**Interfaces:**
- Produces:
  - `public struct CaptureFilter: Sendable { init(includeScreenRecordings: Bool); func decision(for url: URL) -> CaptureDecision }`
  - `public enum CaptureDecision: Equatable, Sendable { case process; case skip(SkipReason) }`、`public enum SkipReason: String, Sendable { case missing, hidden, notScreenCapture, recordingDisabled, alreadyProcessed, directory }`
  - 判定の順: ない → `.missing`、名前が `.` で始まる → `.hidden`、フォルダ → `.directory`、`ScreenCaptureDetector` が false → `.notScreenCapture`、`.mov` で `includeScreenRecordings == false` → `.recordingDisabled`、処理済み → `.alreadyProcessed`、それ以外 `.process`
  - `public enum WriteCompletion { static func waitUntilStable(_ url: URL, interval: Duration = .milliseconds(300), stableChecks: Int = 2, timeout: Duration = .seconds(15)) async -> Bool }`: ファイルの大きさを `interval` ごとに見て、0 より大きい同じ値が `stableChecks` 回続いたら true。消えた・時間切れなら false
  - `public struct FrontmostAppTimeline: Sendable { init(window: TimeInterval = 30); mutating func record(_ name: String, at: Date); func name(at: Date) -> String? }`: `at` 以前で最後に前に出たアプリ。`record` のたびに、最新の 1 件を除いて `window` より古いものを捨てる

- [ ] **Step 1: 失敗するテストを書く**

```swift
func testMovSkippedWhenRecordingsDisabled() { /* "画面収録 2026-12-08 14.32.10.mov" → .skip(.recordingDisabled)、true にすると .process */ }
func testNonScreenshotSkipped()             { /* "notes.png" で属性なし → .skip(.notScreenCapture) */ }
func testProcessedSkipped()                 { /* markProcessed 後 → .skip(.alreadyProcessed) */ }
func testHiddenSkipped()                    { /* ".スクリーンショット 2026-12-08 14.32.10.png" → .skip(.hidden) */ }
func testWaitsUntilSizeIsStable() async {
    // 0.5 秒の間に 3 回追記するタスクを走らせ、waitUntilStable が true を返すのは最後の追記の後であること
}
func testReturnsFalseWhenFileVanishes() async { /* 途中で消す → false */ }
func testTimelinePicksAppAtCaptureTime() {
    var t = FrontmostAppTimeline(); let t0 = Date()
    t.record("Slack", at: t0); t.record("Finder", at: t0 + 4)
    XCTAssertEqual(t.name(at: t0 + 2), "Slack"); XCTAssertEqual(t.name(at: t0 + 5), "Finder")
}
func testTimelineKeepsLatestEvenIfOld() { /* 60 秒前に 1 件だけ → name(at: now) はそのアプリ */ }
```

- [ ] **Step 2: 失敗を確かめる** — Run: `make test` / Expected: FAIL
- [ ] **Step 3: 実装する**
- [ ] **Step 4: 通ることを確かめる** — Run: `make test` / Expected: PASS
- [ ] **Step 5: Commit** — `git commit -m "feat(core): capture filter, write completion and frontmost-app timeline"`

---

### Task 5: FSEvents でフォルダを見る

**Files:**
- Create: `Watching/FolderWatcher.swift`
- Test: `FolderWatcherTests.swift`

**Interfaces:**
- Produces:
  - `public protocol FileEventSource: Sendable { func events() -> AsyncStream<URL> }`（テストで差し替えるための口）
  - `public final class FolderWatcher: FileEventSource, @unchecked Sendable { init(folder: URL, latency: TimeInterval = 0.2) }`: `FSEventStreamCreate` に `kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagNoDefer | kFSEventStreamCreateFlagUseCFTypes`、`kFSEventStreamEventIdSinceNow` を渡し、専用の `DispatchQueue` で動かす。`folder` の直下のファイルで、`ItemCreated` か `ItemRenamed` の印があるものだけ流す（サブフォルダの中は流さない）。ストリームが終わる（`onTermination`）か `deinit` で `FSEventStreamStop` / `Invalidate` / `Release` する
  - C のコールバックには `Unmanaged.passUnretained(self)` を context で渡す。`AsyncStream.Continuation` はロック（`OSAllocatedUnfairLock` か `Mutex`）で守る

- [ ] **Step 1: 失敗するテストを書く**

```swift
func testReportsNewFileInFolder() async throws {
    let watcher = FolderWatcher(folder: dir.url)
    var it = watcher.events().makeAsyncIterator()
    try await Task.sleep(for: .milliseconds(300))
    try Data("x".utf8).write(to: dir.url("a.png"))
    let url = try await withTimeout(.seconds(3)) { await it.next() }
    XCTAssertEqual(url?.lastPathComponent, "a.png")
}
func testIgnoresFilesInSubfolders() async throws { /* sub/b.png を作り、その後 c.png を作る → 最初に届くのは c.png */ }
func testReportsRename() async throws { /* 既にある x.png を y.png に変える → y.png が届く */ }
```

（`withTimeout` は `Support/` に足す小さな関数: 時間内に終わらなければ XCTFail）

- [ ] **Step 2: 失敗を確かめる** — Run: `make test` / Expected: FAIL
- [ ] **Step 3: 実装する**
- [ ] **Step 4: 通ることを確かめる** — Run: `make test` を 3 回続けて / Expected: 3 回とも PASS（不安定なら latency と待ち時間を見直す）
- [ ] **Step 5: Commit** — `git commit -m "feat(core): FSEvents folder watcher"`

---

### Task 6: 監視から名前の変更までの流れ

**Files:**
- Create: `Watching/WatchPipeline.swift`
- Test: `WatchPipelineTests.swift`（`Support/` に、テストから URL を流せる `ManualEventSource` を足す）

**Interfaces:**
- Consumes: Task 4 の `CaptureFilter`・`WriteCompletion`・`FrontmostAppTimeline`、Task 5 の `FileEventSource`、`Snapnamer.process`、`HistoryStore.append`
- Produces:
  - `public enum PipelineEvent: Sendable { case renamed(RenameRecord); case skipped(URL, SkipReason); case failed(URL, String) }`
  - `public actor WatchPipeline { init(folder: URL, source: any FileEventSource, snapnamer: Snapnamer, filter: CaptureFilter, history: HistoryStore, appName: @escaping @Sendable (Date) async -> String?, waitForWrite: @escaping @Sendable (URL) async -> Bool = { await WriteCompletion.waitUntilStable($0) }) }`
  - `func start() -> AsyncStream<PipelineEvent>`: 始めた時点でフォルダの直下にあるファイルの `fileIdentifier` を覚え、それらは処理しない。届いた URL を 1 つずつ順に処理する: filter → 書き込みの終わりを待つ → もう一度 filter → `fileIdentifier` が覚えたものなら飛ばす → `snapnamer.process(fileAt:appName:capturedAt:)`（`capturedAt` はファイルの作成日時、`appName` はその時刻の最前面のアプリ）→ `history.append` → `.renamed`。`SnapnameError.fileMissing` と `.alreadyProcessed` は `.skipped`、それ以外の失敗は `.failed`
  - `func setPaused(_: Bool)`: 止めている間に届いた URL は捨てる（あとで処理しない）。再開したときは、その時点のファイルを覚え直す
  - `func unprocessedCaptures() -> [URL]`: フォルダの直下で `CaptureFilter` が `.process` を返すもの（メニューの「未処理のスクショに名前を付ける…」の件数と対象）
  - `func processExisting(_ urls: [URL]) -> AsyncStream<PipelineEvent>`: 利用者が確認したあとに呼ぶ。上と同じ流れで、覚えたファイルかどうかは見ない

- [ ] **Step 1: 失敗するテストを書く**（`StubAnalyzer`、`MockGenerator` の鎖、`TempDirectory` を使う）

```swift
func testNewScreenshotIsRenamedAndRecorded() async throws
func testExistingFilesAreIgnored() async throws        // start 前からあるスクショの URL を流しても .renamed にならない
func testRenamedFileIsNotProcessedAgain() async throws // .renamed の新しい URL を流す → .skipped(_, .alreadyProcessed)
func testUndoneFileIsNotProcessedAgain() async throws  // history.undo 後の元の URL を流す → .skipped(_, .alreadyProcessed)
func testPausedEventsAreDropped() async throws         // setPaused(true) 中に流す → 何も起きない。再開後も処理しない
func testVanishedFileIsSkipped() async throws          // waitForWrite が false → .skipped(_, .missing)、他のファイルは無事
func testNonScreenshotIsLeftAlone() async throws       // "notes.png" → .skipped(_, .notScreenCapture)、名前はそのまま
func testUsesAppAtCaptureTime() async throws           // appName クロージャに渡る日時がファイルの作成日時
func testProcessExistingRenamesConfirmedFiles() async throws
```

- [ ] **Step 2: 失敗を確かめる** — Run: `make test` / Expected: FAIL
- [ ] **Step 3: 実装する**
- [ ] **Step 4: 通ることを確かめる** — Run: `make test` / Expected: PASS
- [ ] **Step 5: Commit** — `git commit -m "feat(core): watch pipeline from file events to renamed files"`

---

### Task 7: アプリの土台（XcodeGen・メニューバー・起動時の準備）

**Files:**
- Create: `project.yml`、`Config/Base.xcconfig`、`Config/Debug.xcconfig`、`Config/Release.xcconfig`、`Snapname/SnapnameApp.swift`、`Snapname/Info.plist`（XcodeGen が作る）、`Snapname/Snapname.entitlements`、`Snapname/Support/Warmup.swift`、`Snapname/Assets.xcassets`（AppIcon は空でよい）
- Modify: `Makefile`、`.gitignore`（`build/` を足す）、`README.md`（`make app`）

**Interfaces:**
- Produces:
  - `project.yml`: `name: Snapname`、`options.bundleIdPrefix: party.yoriai`、`deploymentTarget.macOS: "26.0"`、`developmentLanguage: ja`、`packages.SnapnameCore.path: SnapnameCore`、`configFiles` に Debug / Release。ターゲット `Snapname`（`type: application`、`platform: macOS`、`SWIFT_VERSION: "6.0"`、`GENERATE_INFOPLIST_FILE: YES`、`INFOPLIST_KEY_LSUIElement: YES`、`INFOPLIST_KEY_CFBundleDisplayName: snapname`、`MARKETING_VERSION: "0.1.0"`、`CURRENT_PROJECT_VERSION: "1"`、`PRODUCT_BUNDLE_IDENTIFIER: party.yoriai.snapname`、`ENABLE_HARDENED_RUNTIME: YES`）。`info.properties` に `SnapnameOtherEditionBundleID: $(SNAPNAME_OTHER_EDITION_BUNDLE_ID)` と `SnapnameAppGroupID: $(SNAPNAME_APP_GROUP_ID)`。`entitlements.properties` は Global Constraints の 4 つ（App Group の権限は Plan 3 で、`SNAPNAME_APP_GROUP_ID` があるときだけ入れる）
  - `Config/Base.xcconfig`: `DEVELOPMENT_TEAM = $(SNAPNAME_TEAM_ID)`、`SNAPNAME_OTHER_EDITION_BUNDLE_ID = party.yoriai.snapname.direct`、`CODE_SIGN_IDENTITY = -`、`CODE_SIGN_STYLE = Manual`（Plan 3 で、Team ID があるときの署名に直す。そう書いたコメントを付ける）、最後に `#include? "Local.xcconfig"`
  - `SNAPNAME_TEAM_ID` と `SNAPNAME_APP_GROUP_ID` は、コミットする xcconfig と project.yml では定義しない（定義すると環境変数より xcconfig が勝つため）。xcodebuild は環境変数をビルド設定として読むので、環境変数でも `Config/Local.xcconfig` でも入り、どちらもなければ空に展開される。Step 3 で、環境変数 `SNAPNAME_APP_GROUP_ID=TEST123.example.app` を付けてビルドしたとき Info.plist の `SnapnameAppGroupID` がその値になり、付けないとき空になることを `plutil -p` で確かめる
  - `Config/Local.xcconfig.example`（`SNAPNAME_TEAM_ID = ABCDE12345`、`SNAPNAME_APP_GROUP_ID = ABCDE12345.party.yoriai.snapname`）をコミットし、`.gitignore` に `Config/Local.xcconfig` を足す。README に、環境変数か Local.xcconfig で入れることを書く
  - `Makefile`: `app:` → `xcodegen generate && xcodebuild -project Snapname.xcodeproj -scheme Snapname -configuration Debug -derivedDataPath build build`。`run:` → `app` の後に `open build/Build/Products/Debug/Snapname.app`
  - `SnapnameApp`: `@main struct SnapnameApp: App`。`MenuBarExtra("snapname", systemImage: "text.viewfinder")` に「終了」だけ（中身は Task 9）。`Settings { Text("…") }` の仮置き（Task 10）
  - `Warmup.run()`: 起動時に `Task.detached(priority: .utility)` で、Foundation Models が使えれば `LanguageModelSession(instructions: Prompt.instructions).prewarm()`、そして 64×64 の白い画像で `VisionAnalyzer().analyze` を 1 回。失敗は無視する。`Prompt` が `internal` なら、`SnapnameCore` に `public static func prewarm()` を `FoundationModelsGenerator` に足して使う

- [ ] **Step 1: ファイルを作る**（上のとおり）
- [ ] **Step 2: ビルドを確かめる** — Run: `make app` / Expected: `** BUILD SUCCEEDED **`、Swift の警告なし
- [ ] **Step 3: 起動を確かめる** — Run: `make run`、数秒後に `pgrep -x Snapname` / Expected: プロセスがあり、Dock にアイコンが出ない。`codesign -d --entitlements - build/Build/Products/Debug/Snapname.app` に 4 つの権限がある。確かめたら `pkill -x Snapname`。続けて、上の `SnapnameAppGroupID` の確認（環境変数ありとなしの 2 回ビルド）。実際の Team ID で `git grep -n` して、何も出ないことも確かめる
- [ ] **Step 4: Commit** — `git commit -m "feat(app): XcodeGen project, menu bar shell and warm-up"`

---

### Task 8: フォルダのアクセス権と監視をつなぐ

**Files:**
- Create: `Snapname/Access/FolderAccess.swift`、`Snapname/Access/EditionCheck.swift`、`Snapname/Support/FrontmostAppObserver.swift`、`Snapname/AppModel.swift`
- Modify: `Snapname/SnapnameApp.swift`

**Interfaces:**
- Consumes: Task 3 の `SettingsStore`・`SettingsLocation`、Task 6 の `WatchPipeline`、Task 2 の `HistoryStore`
- Produces:
  - `FolderAccess`: `func chooseFolder() async -> URL?`（`NSOpenPanel`。フォルダだけ、複数不可、最初に開く場所はデスクトップ、`message` は「スクショの保存先を変えている人は、そのフォルダを選んでください」）、`func save(_ urls: [URL])`（`.withSecurityScope` の bookmark を `UserDefaults.standard` の `watchedFolderBookmarks` に保存）、`func resolve() -> [URL]`（古くなった bookmark は作り直し、解決できないものは捨てる）。使う間は `startAccessingSecurityScopedResource()` を呼んだままにし、監視をやめるときに `stop…` を呼ぶ
  - `EditionCheck.otherEditionIsRunning() -> Bool`: Info.plist の `SnapnameOtherEditionBundleID` で `NSRunningApplication.runningApplications(withBundleIdentifier:)` が空でないか
  - `FrontmostAppObserver`: `NSWorkspace.didActivateApplicationNotification` を受けて `FrontmostAppTimeline` に記録する。`func name(at: Date) -> String?`
  - `@MainActor @Observable final class AppModel`: `folders: [URL]`、`isPaused: Bool`、`recent: [RenameRecord]`、`settings: SnapnameSettings`、`blockedByOtherEdition: Bool`。`start()` で、もう一方の版が動いていれば `blockedByOtherEdition = true` にして監視しない。そうでなければフォルダごとに `WatchPipeline`（`FolderWatcher`、`Snapnamer(chain: .make(settings.provider), options: settings.naming)`、`CaptureFilter(includeScreenRecordings:)`）を作って始める。`.renamed` を受けたら `recent` を更新し、通知に渡す（通知は Task 9。ここでは `onRenamed: ((RenameRecord) -> Void)?` の口だけ）
  - 設定の場所: `SettingsLocation.appGroupID(infoDictionary: Bundle.main.infoDictionary)` が nil でなく、`FileManager.default.containerURL(forSecurityApplicationGroupIdentifier:)` があれば `<それ>/settings.json`、なければ `Application Support/snapname/settings.json`。履歴は `Application Support/snapname/history.json`
  - `func updateSettings(_:)`: 保存し、監視を作り直す
  - `func setPaused(_:)`、`func addFolder() async`、`func removeFolder(_:)`

- [ ] **Step 1: 実装する**（ここは画面とつなぐ層なので単体テストは書かない。判断は Task 4〜6 で確かめ済み）
- [ ] **Step 2: ビルドを確かめる** — Run: `make app` / Expected: BUILD SUCCEEDED、警告なし
- [ ] **Step 3: Commit** — `git commit -m "feat(app): folder access, edition check and watching"`

---

### Task 9: 通知とメニュー

**Files:**
- Create: `Snapname/Notify/Notifier.swift`、`Snapname/Views/MenuContent.swift`
- Modify: `Snapname/AppModel.swift`、`Snapname/SnapnameApp.swift`

**Interfaces:**
- Produces:
  - `Notifier`（`UNUserNotificationCenterDelegate`）: カテゴリ `renamed` に `UNNotificationAction(identifier: "undo", title: "元に戻す")` と `UNTextInputNotificationAction(identifier: "edit", title: "名前を編集", textInputButtonTitle: "変更", textInputPlaceholder: "新しい名前")`。本文は新しいファイル名、`userInfo["recordID"]` に記録の ID。`warnings` があれば本文の 2 行目に「タグを付けられませんでした」など。通知の許可がなければ通知を出さず、メニューバーのアイコンを 2 秒だけ `text.viewfinder` から `checkmark.circle` に変える（`AppModel.flash`）
  - 「元に戻す」→ `HistoryStore.undo(id:)`、「名前を編集」→ `HistoryStore.rename(id:toBaseName:)`。失敗したら理由を通知で出す（`.originalNameTaken` は「元の名前のファイルが既にあります」、`.fileChanged` / `.renamedFileMissing` は「ファイルが移動または変更されたため戻せません」）
  - `MenuContent`（`MenuBarExtra` の `.menu` スタイル）: 先頭に状態（監視中のフォルダ名、または「一時停止中」、または `blockedByOtherEdition` のとき「もう一方の snapname が動いています」）、「一時停止」/「再開」、「最近の名前」サブメニュー（20 件。各項目は `元の名前 → 新しい名前`、その下に「元に戻す」「Finder で表示」（`NSWorkspace.activateFileViewerSelecting`））、「このフォルダの未処理のスクショに名前を付ける…」（フォルダごと。`unprocessedCaptures()` の件数を `NSAlert` で見せ、「名前を付ける」を押したときだけ `processExisting`。0 件なら「未処理のスクショはありません」）、「設定…」（`SettingsLink`）、「終了」

- [ ] **Step 1: 実装する**
- [ ] **Step 2: ビルドを確かめる** — Run: `make app` / Expected: BUILD SUCCEEDED、警告なし
- [ ] **Step 3: Commit** — `git commit -m "feat(app): rename notifications with undo/edit and the menu"`

---

### Task 10: 設定画面と初回の案内

**Files:**
- Create: `Snapname/Views/SettingsView.swift`、`Snapname/Views/OnboardingView.swift`
- Modify: `Snapname/SnapnameApp.swift`、`Snapname/AppModel.swift`

**Interfaces:**
- Produces:
  - `SettingsView`（`Form`、タブなし）:
    - LLM: `Picker`（Apple Intelligence / Ollama / LLM を使わない）。Ollama のときだけ URL・モデル名・「画像も渡す」・時間切れ（秒、1〜120）。URL が `OllamaGenerator(baseURL:model:).isRemote` なら赤字で「画面の内容（と、オンなら画像）が <host> に送られます」
    - Apple Intelligence の状態: `SystemLanguageModel.default.availability` を言葉にする（使える / この Mac は対応していない / Apple Intelligence がオフ / モデルの準備中）
    - 名前の言語: 英語だけ（A）/ 画面の言語（B）/ 英語の名前と日本語・英語のタグ（C、既定）
    - 名前の形: 日時を付ける・日時の形（`TextField`、下に今の時刻での見本を出す）・最大の文字数（20〜120）
    - 監視するフォルダ: 一覧と「追加…」「削除」
    - 画面収録も対象にする
    - ログイン時に起動: `SMAppService.mainApp.status` を見せ、切り替えで `register()` / `unregister()`
    - 変更は `AppModel.updateSettings` で保存する
  - `OnboardingView`（初回だけ。`UserDefaults` の `onboardingDone` が false のとき `Window` で開く）: 1. フォルダを選ぶ（`FolderAccess.chooseFolder`）→ 2. 通知を許可する（`requestAuthorization(options: [.alert, .sound])`）→ 3. ログイン時に起動するか → 4. Apple Intelligence が使えるかを表示し、使えなければ「設定で Ollama を選べます」。完了で `onboardingDone = true` にして監視を始める。LSUIElement のアプリなので、開くときに `NSApp.activate()` を呼ぶ

- [ ] **Step 1: 実装する**
- [ ] **Step 2: ビルドを確かめる** — Run: `make app` / Expected: BUILD SUCCEEDED、警告なし
- [ ] **Step 3: Commit** — `git commit -m "feat(app): settings window and first-run onboarding"`

---

### Task 11: 実際に動かして確かめる（人が操作する）

**Files:**
- Modify: `README.md`（アプリの使い方、`make run`、確かめた結果の要約）

フォルダを選ぶ画面や通知のボタンは自動では押せないので、利用者に操作してもらい、結果を記録する。

- [ ] **Step 1: 起動して初回の案内を通す** — `make run`。デスクトップを選び、通知を許可する
- [ ] **Step 2: 確かめる項目**（各項目に結果と、名前が変わるまでの秒数を書く）
  1. ⌘⇧3 で撮る → サムネイルが消えてから 5 秒以内に名前が変わる。通知が出る。Finder にタグがある
  2. 通知の「元に戻す」→ 元の名前に戻り、タグが消え、もう一度名前が変わることはない
  3. 通知の「名前を編集」→ 入れた名前になる
  4. 起動直後の 1 枚目の秒数（温めの効果。Plan 1 では 48 秒）
  5. 一時停止中に撮る → 変わらない。再開しても変わらない
  6. メニューの「未処理のスクショに名前を付ける…」→ 件数が出て、確認したときだけ変わる
  7. 設定で言語を A にする → 次のスクショのタグが英語だけ
  8. デスクトップの普通のファイル（`notes.png` など）を置く → 変わらない
  9. `mdfind` でタグの日本語の語から見つかる
- [ ] **Step 3: 結果を README の「確かめたこと」に書き、Commit** — `git commit -m "docs: record the first live run of the menu bar app"`
