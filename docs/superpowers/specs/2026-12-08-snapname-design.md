# snapname 設計

- **Date**: 2026-12-08
- **Status**: Approved（2026-12-08）

## 何を作るか・なぜ

Mac でスクリーンショット（と、設定でオンにすれば画面収録）を撮ると、中身を読み取って意味のあるファイル名に自動で付け替えるメニューバーアプリ。
`スクリーンショット 2026-12-08 14.32.10.png` のような名前では、あとで探せず、共有や資料に貼るときも名前を打ち直す手間がかかる。

利用者がスクショをどう使うか（ここから名前の決め方を決めた）:

1. **あとで探す** → ファイル名に加えて、Finder タグ（と、できれば Spotlight のキーワード）に日本語を含む語を書き、Spotlight で中身から探せるようにする
2. **誰かに共有する** → どこにアップロードしても崩れない名前（英小文字・数字・ハイフン、長さの上限あり）
3. **資料に貼る** → 名前を見ただけで中身がわかり、時刻順に並ぶ

画像は Mac の外に出さない（Apple Intelligence も Ollama もローカルで処理する）。これを公開するときの売りにする。

## ゴール

- スクショのファイルができてから数秒（目安 5 秒以内）で名前が変わり、通知から「元に戻す」「名前を編集」ができる
- Apple Intelligence（Foundation Models）を標準にし、設定で Ollama（ローカル LLM）に切り替えられる
- App Store で配布する。エンジニアには curl のワンライナーと Homebrew Cask でも入れられるようにする
- GitHub で public にする OSS

## やらないこと

- クラウドの LLM（OpenAI・Anthropic など）の公式な対応。Ollama の接続先 URL は自由に入れられるが、既定は localhost
- スクショの編集・注釈・クラウドへのアップロード
- 撮ったあとの整理（フォルダ分け、重複の削除）。名前とタグを付けるだけ
- macOS 26 より前の OS への対応

## 失敗とみなすこと（動いていても）

- 利用者が気づかないうちに画像が端末の外に送られる
- スクショではないファイルの名前を変える
- 名前の変更でファイルを失う・上書きする
- 既にあるスクショを、利用者が頼んでいないのにまとめて改名する
- 処理が遅く、撮ってすぐ資料に貼りたい人を待たせる

## 制約

- **OS**: macOS 26 以上（Foundation Models が使えるのは macOS 26 から）。Apple Intelligence に対応していない Mac、またはオフにしている Mac でも動く（代わりの手段は下）
- **App Store 版はサンドボックス**: 保存フォルダは利用者に選んでもらい、security-scoped bookmark で覚える。Ollama を使うため `com.apple.security.network.client` を付ける。他のアプリの設定（`com.apple.screencapture` など）は読めない前提で作る
- **画面に浮かぶサムネイル**: macOS の既定では撮影後に約 5 秒サムネイルが出て、消えてからファイルが書かれる。サムネイルからのドラッグはファイルができる前に終わるので snapname とはぶつからない。5 秒の目標はファイルができてから数える
- **リポジトリは public**: 証明書・API キー・App Store Connect の鍵はコミットしない。Team ID と App Group の ID もリポジトリに書かず、環境変数（`SNAPNAME_TEAM_ID`・`SNAPNAME_APP_GROUP_ID`）か git に入れない `Config/Local.xcconfig` から入れる（OSS を fork した人が自分の値でビルドできるように。2026-12-08 に変更）
- **ライセンスは MIT**（`LICENSE` をリポジトリの直下に置く）。依存するライブラリも MIT と両立するもの（MIT・BSD・Apache-2.0 など。Sparkle は MIT）に限る
- **無料**。App Store 版も直接配布版も同じ機能で、課金・広告・StoreKit はない
- **Apple Developer のアカウントは yoriaistudio と共用**（yoriaistudio のチーム。ID は Local.xcconfig / 環境変数で渡す）。bundle ID は yoriaistudio の決まりに合わせて `party.yoriai.snapname`
- **作りは yoriaistudio の iOS アプリに合わせる**: `project.yml`（XcodeGen）から作り `.xcodeproj` はコミットしない、ロジックは Swift Package に置いて `swift test` で試す、Makefile から操作する（`apps/kanetame-ios` と同じ）

## 作り方の候補（A を採用）

| 案 | 内容 | 得失 |
| --- | --- | --- |
| **A. 一つのアプリ + 共有の中心部分（採用）** | `SnapnameCore`（Swift Package）に名前を作る処理を置き、メニューバーの SwiftUI アプリと CLI が使う。ビルド設定で App Store 版と直接配布版を出し分ける | 一つのコードで App Store と curl のインストールを両方満たす。CLI と App Intents を足しやすい。ビルド設定 2 つの管理が少し手間 |
| B. 常駐プロセス（launchd）+ 設定アプリ | 常駐をアプリから分ける | エンジニア好みだが、App Store のサンドボックスと審査で補助プロセスと起動の仕組みが重い |
| C. ショートカット（App Intents）+ フォルダアクション | 最小の実装 | 通知からの取り消し・設定画面・安定した監視が作りにくい。App Intents は A にあとから足せる |

利用者が A を選んだ。

## 決めたこと

### 1. リポジトリの構成

```
snapname/
  project.yml              # XcodeGen。.xcodeproj はコミットしない
  Config/                  # Base / Debug / Release / AppStore / Direct の xcconfig
  Snapname/                # メニューバーのアプリ（画面・通知・監視・設定）
  SnapnameCore/            # Swift Package: 解析・LLM・名前の整形・名前の変更・履歴
  snapname-cli/            # CLI（SnapnameCore を使う）
  scripts/install.sh       # curl でのインストール
  docs/adr/                # 決めたことの記録（yoriaistudio と同じ書き方）
  Makefile
```

GitHub: `shoot16625/snapname`（public）。

### 2. 配布は 2 つのビルド設定から

| | App Store 版 | 直接配布版 |
| --- | --- | --- |
| 署名 | Apple Distribution（App Store） | Developer ID + 公証（notarization） |
| サンドボックス | あり | アプリはあり（同じ権限にして、動きの差を減らす）。同梱の CLI はサンドボックスなし |
| 更新 | App Store | Sparkle 2（サンドボックスで動かすため、Installer の XPC サービスの設定が要る。appcast は GitHub Releases / Pages） |
| 入れ方 | App Store | `curl -fsSL https://raw.githubusercontent.com/shoot16625/snapname/main/scripts/install.sh \| bash`、Homebrew Cask（`shoot16625/homebrew-tap`） |
| CLI | なし | `snapname` コマンドを同梱（install.sh が `~/.local/bin` か `/usr/local/bin` にリンク） |

- 2 つは同じ bundle ID だと同じ Mac で混ざるので、直接配布版の bundle ID は `party.yoriai.snapname.direct` にする。App Group の ID は 2 つの版で同じにし（配布のビルドで同じ `SNAPNAME_APP_GROUP_ID` を入れる）、`settings.json` を共有する。版を乗り換えても設定が残り、どちらの版の利用者も CLI で同じ設定を使える。2 つは同時には動かないので、書き込みはぶつからない（2026-12-08 に変更）
- install.sh は GitHub Releases の最新の zip を取り、署名と公証を `spctl` で確かめてから `/Applications` に置く。書き込めなければ `~/Applications` に置く。sudo は求めない

### 3. 新しいスクショの見つけ方

- 主な経路は FSEvents でのフォルダの監視（Spotlight の索引の遅れで 5 秒の目標を削らないため）。スクショかどうかは、ファイルの拡張属性 `com.apple.metadata:kMDItemIsScreenCapture` で判定し、ない場合はファイル名の形（macOS の言語ごとの「スクリーンショット」「Screenshot」「画面収録」「Screen Recording」）で判定する。画面収録（.mov）にはこの属性が付かない（拡張属性なし）。代わりに、新しい macOS の画面収録は QuickTime のメタデータの author が `ReplayKitRecording` なので、拡張属性がない .mov / .mp4 はこれで判定する（AVFoundation で読む。古い録画にはなく、検出しない）。拡張属性があればそれが先に決める
- 処理の対象は、監視を始めた後にできたファイルだけ。起動時・再開時に既にあるファイルは触らない。一時停止の間や終了中に撮られた分も後から処理しない（利用者が知らないうちに改名されるのを避けるため）。過去のスクショは、メニューの「このフォルダの未処理のスクショに名前を付ける…」（件数を見せて確認する）か CLI で処理する
- 監視するフォルダは初回に選んでもらう。開くパネルはデスクトップを最初に開き、「スクショの保存先を変えている人は、そのフォルダを選んでください」と書く（サンドボックスから保存先の設定を読めないため）
- ファイルの書き込みが終わるのを待ってから処理する（大きさが 2 回続けて変わらない、など）
- 変える直前に、ファイルがまだ元の名前で存在し、処理済みの印がないことを確かめる。消えていた・別の名前になっていたら何もしない。名前の変更は同じフォルダの中の rename なので、開いているアプリやドラッグ中の参照（ファイルの ID）は保たれる
- App Store 版と直接配布版が同じ Mac で同時に動いていたら、後から起動した方が「もう一方が動いています」と出して監視を始めない（App Group の印で見分ける）

### 4. 中身の読み取り（Vision）

- `RecognizeTextRequest`（文字認識。日本語と英語）、`ClassifyImageRequest`（何が写っているか）を使う
- 最前面のアプリ名を材料に足す。サムネイルのせいでファイルができるのは撮影から最大 5 秒ほど後になるため、最前面のアプリが切り替わるたびに時刻と一緒に覚えておき（直近 30 秒）、ファイルの作成日時（撮った時刻）の時点のアプリを使う
- 画面収録は、最初・真ん中・最後の 3 フレームを `AVAssetImageGenerator` で取り出し、同じように読む。画面収録はオフが既定

### 5. 名前を作る（LLM）

- 入力は「読み取った文字（長さに上限）・分類の上位の語・アプリ名」。画像そのものは渡さない（Foundation Models の標準のモデルは文字が入力のため。Ollama で視覚のモデルを選んだときだけ、画像を渡す設定を出す）
- 出力は構造化したもの（Foundation Models の `@Generable`、Ollama は JSON の形を指定）:
  - `slug`: 英語、2〜6 語
  - `slugLocalized`: 言語の設定が B のときに使う、画面の言語での名前
  - `keywords`: 日本語と英語を含む 3〜8 語（タグに使う）
- **使う LLM の選び方**
  1. 設定で Ollama を選んでいれば Ollama（`http://localhost:11434` が既定。URL とモデル名を設定で変えられる。localhost 以外の URL を入れたら「画像の内容が外に送られます」と表示する）
  2. それ以外で Foundation Models が使えれば Foundation Models
  3. どちらも使えない・失敗した・時間切れ（目安 4 秒。5 秒の目標に収めるため。Ollama は設定で延ばせる）なら、読み取った文字から重要な語を取り出して名前を作る（LLM なし）。それも作れなければアプリ名だけ（例: `2026-12-08_1432_safari.png`）

### 6. 名前の形

```
{日時}_{slug}.{拡張子}
2026-12-08_1432_slack-deploy-error-dialog.png
```

- 日時の形と、付けるかどうかは設定で変えられる（既定は `yyyy-MM-dd_HHmm`）。日時は撮った時刻（ファイルの作成日時）
- slug は英小文字・数字・ハイフンだけ。名前全体の上限は既定 60 文字（設定で変えられる）。語の切れ目で切る
- **言語の設定**（既定は C）
  - A: 英語の名前だけ。タグも英語
  - B: 画面の言語での名前（日本語など）。ファイル名に使えない文字だけ除く
  - C: 英語の名前、タグに日本語と英語の両方
- 同じ名前があれば `-2`、`-3` を付ける。上書きはしない

### 7. タグと検索

- Finder タグ（`URLResourceValues.tagNames`）に keywords を書く。既にあるタグは残す
- Spotlight のキーワード（`kMDItemKeywords` の拡張属性）にも書けるなら書く。サンドボックスの中で書けて、Spotlight が索引するかは作る人が確かめる。だめならタグだけにする
- 「snapname」という目印のタグは付けない（タグの一覧を汚すため）。処理済みかどうかは独自の拡張属性（`party.yoriai.snapname.processed`）で見分け、同じファイルを二度処理しない

### 8. 名前を変えたあと

- 通知（`UNUserNotificationCenter`）で新しい名前を出し、「元に戻す」「名前を編集」のボタンを付ける。通知の許可がなければ、メニューバーのアイコンに一瞬印を出すだけ
- メニューバーのメニューに最近の 20 件の履歴（元の名前 → 新しい名前）を出し、そこからも戻せる・Finder で表示できる
- 「元に戻す」は、ファイルが新しい名前のままのときだけ元の名前に戻し、書いたタグも外す
- 履歴は Application Support に JSON で持つ（画像や読み取った文字は持たない）

### 9. メニューバーと設定

- メニューバーだけに出す（`LSUIElement`）。メニュー: 一時停止・再開、最近の履歴、設定、終了
- ログイン時に起動（`SMAppService.mainApp`）。初回の案内で聞く
- 設定の項目:
  - LLM: Apple Intelligence / Ollama（URL・モデル名・画像も渡すか）
  - 名前の言語: A / B / C
  - 名前の形: 日時を付けるか・日時の形・最大の文字数
  - 監視するフォルダ（複数可）
  - 画面収録も対象にするか
- 初回の案内: フォルダの選択 → 通知の許可 → ログイン時に起動 → Apple Intelligence が使えるかを表示（使えなければ Ollama の案内）

### 10. CLI（直接配布版）

- `snapname rename <file...>`（手で名前を付ける）、`snapname suggest <file>`（名前の案を出すだけで変えない。`--json`）
- CLI はサンドボックスなしの単体の実行ファイル（Developer ID で署名）。ターミナルから起動するので、サンドボックスを付けると引数のファイルに触れないため
- 設定は App Group のフォルダの `settings.json` に置き（App Group の ID は環境変数 `SNAPNAME_APP_GROUP_ID` から。Team ID を前に付ける形を勧める）、アプリと CLI で共有する。`--provider` `--lang` で上書きできる

### 11. テスト

- `SnapnameCore` に `swift test`: 名前の整形（文字の除き方・長さ・重複の付け方）、LLM の出力の読み取り、代わりの手段の順番、履歴と取り消し
- スクショの見本（日本語・英語の画面）を `Tests/Fixtures` に置き、Vision から名前までを通しで確かめる。LLM はモックにする（Foundation Models と Ollama の本物は手動の確認）

## 作る人に任せること

- Swift の型とファイルの分け方、`SnapnameCore` の公開する API
- Foundation Models に渡す指示（プロンプト）の文面と、読み取った文字の上限の値
- Sparkle の appcast の置き場所（Releases か Pages か）、Homebrew tap の作り方
- アイコンと画面の見た目（メニューバーのアイコンは単色の SF Symbols 風）
- 書き込みが終わったと判断する方法の細部
- ADR を何本に分けて書くか

