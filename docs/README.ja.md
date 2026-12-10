# snapname

[English](../README.md) | 日本語

![snapname はスクリーンショットの名前を中身から付けます](images/hero.ja.png)

snapname は、スクリーンショットの名前を中身から付け直す macOS のアプリです。画面の文字の読み取りと画像の分類を Mac の中で行い、短く意味の分かるファイル名を付けます。

## インストール

Apple シリコンの Mac と macOS 26 以降が必要です。

```
curl -fsSL https://raw.githubusercontent.com/shoot16625/snapname/main/scripts/install.sh | bash
```

または Homebrew で:

```
brew install --cask shoot16625/tap/snapname
```

どちらも `Snapname.app` を `/Applications` に置き、`snapname` コマンドを PATH の通った場所に置きます（スクリプトは `/usr/local/bin` に、書き込めなければ `~/.local/bin` にリンクします）。スクリプトで入れたものを消すには: `curl -fsSL https://raw.githubusercontent.com/shoot16625/snapname/main/scripts/install.sh | bash -s -- --uninstall`。

アプリは自分では更新しません。起動時と 1 日 1 回、GitHub に最新のリリースを問い合わせ（あなたやファイルについての情報は送りません）、新しいバージョンがあればメニューに表示し、通知も 1 回出します。設定画面でバージョンの確認と「今すぐ確認」ができます。更新は `brew update && brew upgrade --cask snapname` か、インストールスクリプトをもう一度実行してください（どちらのコマンドもメニューからコピーできます）。

## 開発

```
make test
```

## アプリ

```
make app    # XcodeGen で Snapname.xcodeproj を作り、build/Build/Products/Debug/Snapname.app をビルドする
make run    # ビルドしてアプリを開く
```

Team ID と App Group ID はリポジトリに入れていません。環境変数 `SNAPNAME_TEAM_ID` と `SNAPNAME_APP_GROUP_ID` で渡すか、`Config/Local.xcconfig.example` を `Config/Local.xcconfig`（git の管理外）にコピーして書き換えてください。どちらもなければ、アプリはその場の署名（ad hoc）になります。`make app` のビルドには App Group の権限がないので、設定はアプリ自身の Application Support フォルダに置きます。リリース用のビルド（`make release`）には権限があり、App Group を通して `settings.json` を CLI と共有します。

### カメラの写真

設定で「カメラの写真も対象にする」をオンにすると、iPhone から AirDrop した `IMG_1234.HEIC` のようなカメラの写真にも名前を付けます。AirDrop の写真は「ダウンロード」フォルダに届くので、そのフォルダを監視対象に加えてください。メタデータにカメラの情報がある画像を写真として扱います。スクリーンショットが写真として扱われることはありません。写真は写っている内容から名前を付け、日時には撮影日時を使い、その間に撮影場所を入れます（例：`2026-11-28_2015_ebisu_wine-glasses-counter.jpg`）。

- Apple Intelligence が写真そのものを見るのは macOS 27 以降です。macOS 26 では画像分類のラベルしか渡せないので、名前が大まかになります。Ollama や LM Studio でも、画像に対応したモデルで「画像も送信する」をオンにすれば写真を見ます。
- 文字の少ないスクリーンショット（図、グラフ、ゲーム画面など）も、macOS 27 以降では Apple Intelligence に画像を見せます。文字の多いスクリーンショットは、これまで通り文字から名前を付けます。
- 撮影場所は、写真の GPS 情報を Apple の地図サービスに送って調べます。位置情報を Mac の外に出したくない場合は、「撮影場所を名前に入れる」をオフにしてください（CLI では `--no-place`）。
- カメラで撮った動画は名前を変えません。

### 手で確かめたこと（最初の実機での確認、2026-12-08）

macOS 27、Apple Intelligence はオン、スクリーンショットはフローティングサムネールなしで `~/Pictures` に保存、アプリは `make app` でビルド（ad hoc 署名）。

| 確かめたこと | 結果 |
|---|---|
| ⌘⇧4 のスクリーンショットの名前が変わり、通知が出て、Finder のタグが付く | 合格。ファイルができてから約 4 秒 |
| 通知から元に戻す | 合格。元の名前に戻り、タグとキーワードが外れ、もう一度名前を変えられることもない |
| 通知から名前を編集する | 合格。入力した名前に変わり、履歴も更新される |
| 起動直後の最初のスクリーンショット | 合格。5 秒（起動時の準備を入れる前は 48 秒） |
| 一時停止中に撮って、再開する | 合格。手を付けない |
| 「未処理のファイルに名前を付ける…」 | 合格。macOS の日時の名前のままのファイルだけを数える（手で名前を変えた 6 件は除き 10 件）。キャンセルでは何も変わらず、実行で 10 件すべての名前が変わる |
| 言語「英語のみ」 | 合格。タグは英語だけ |
| スクリーンショットの印のない普通の画像をフォルダに置く | 合格。手を付けない |
| 日本語のタグで Spotlight 検索（`mdfind`） | 合格 |
| 前からあるスクリーンショットをプレビューで編集して保存する | 合格。手を付けない |

確認中に直したこと: 手で名前を変えたスクリーンショットがまとめて名前を付ける対象に入っていた。ページの中身ではなくブラウザの名前（「google-chrome」）が名前に使われていた。言語の設定 C で英語のタグしか付かなかった。初回の案内に、スクリーンショットの保存先の調べ方がなかった。

## CLI

```
make cli    # snapname-cli/.build/release/snapname をビルドする

snapname suggest [--json] <file>               # 名前は変えずに、付ける名前を表示する
snapname rename [--force] [--dry-run] <file>...  # 各ファイルの名前を変えてタグを付ける
```

共通のオプション: `--provider apple|ollama|lmstudio|keywords`（既定は `apple`）、`--lang english|localized|bilingual`（既定は `bilingual`）、`--ollama-url`（既定は `http://localhost:11434`）、`--lmstudio-url`（既定は `http://localhost:1234`。先に LM Studio のローカルサーバーを起動しておく）、`--model`（Ollama か LM Studio のうち、選んでいる方のモデル名）、`--send-image`（画像も Ollama か LM Studio に送る。既定はオフ）、`--no-timestamp`、`--no-place`（カメラの写真の名前に撮影場所を入れない）、`--max-length <n>`（既定は 60）、`--timeout <秒>`（既定は 4）、`--debug`（プロンプト、各生成手段の答え、それを使ったかどうかを標準エラーに出す。アプリも `SNAPNAME_DEBUG=1` を付けて起動すると同じものを出す）。

`rename` はファイルごとに `old -> new` を出し、失敗は標準エラーに出し、1 件でも失敗すると終了コード 1 で終わります。

## リリース

```
make release-check   # 同じ梱包を、ad hoc 署名・公証なしで行う
make release         # Developer ID で署名し、公証する: dist/Snapname.zip と dist/snapname.rb
gh release create v<version> dist/Snapname.zip --generate-notes
```

`make release` には、`SNAPNAME_TEAM_ID` と `SNAPNAME_APP_GROUP_ID`、そのチームの「Developer ID Application」証明書がキーチェーンにあること、`xcrun notarytool store-credentials snapname-notary --apple-id <apple-id> --team-id <team-id>` で一度作った notarytool のプロファイルが必要です。公開したら、`dist/snapname.rb` を `shoot16625/homebrew-tap` の `Casks/` にコピーします。バージョンは `project.yml` の `MARKETING_VERSION` から取ります。
