# dotfiles

macOS / Ubuntu / Debian / Windows の開発環境を [chezmoi](https://www.chezmoi.io/) で再現する dotfiles。

- シェル: bash / zsh / fish / PowerShell の設定と Starship のプロンプト
- ターミナル: Ghostty・tmux・Windows Terminal の設定 (配色は Dracula)
- ツール: Homebrew / apt / winget / mise による CLI・GUI アプリの導入と設定
- コーディングエージェント: Claude Code / Codex / Antigravity / Grok の設定・skill・サブエージェント
- OS のシステム設定

公開リポジトリなので、非公開の設定 (SSH ホスト定義・業務用 Git 設定・IME 辞書など) は [age](https://age-encryption.org/) で暗号化して置き、age 秘密鍵・SSH 秘密鍵・API キーは 1Password から取得する。

## セットアップ

### 1. 事前準備

`curl` と `git` を入れる。

```sh
# macOS の場合 (表示されるダイアログから Command Line Tools を入れる)
xcode-select --install
# macOS でダイアログが出ないとき (SSH 越し等)。<Label> は --list が表示する Command Line Tools の Label
softwareupdate --list
sudo softwareupdate --install "<Label>"

# Ubuntu / Debian の場合
sudo apt update && sudo apt install -y curl git

# Windows の場合 (実行後に PowerShell を開き直す)
winget install --id Git.Git --exact --source winget
```

Windows で winget を使えないとき (初回サインイン直後で App Installer の登録が済んでいない等) は、[Git for Windows](https://gitforwindows.org/) を入れる (App Installer の登録は適用時に行う)。
App Installer 自体が入っていない Windows では、適用の前に Microsoft Store から App Installer を入れる (Microsoft Store の無い Windows Server・Windows Sandbox は対象外)。

### 2. 適用

```sh
# macOS / Linux の場合
sh -c "$(curl -fsSL get.chezmoi.io)" -- -b "$HOME/.local/bin" init --apply --depth=1 https://github.com/msageha/dotfiles.git && bash ~/.local/share/chezmoi/install/common/secrets.sh

# Windows の場合 (標準の Windows PowerShell 5.1 で動く)
iex "&{$(irm 'https://get.chezmoi.io/ps1')} -b '$HOME\.local\bin'"
$env:Path = "$HOME\.local\bin;$env:Path"
[Environment]::SetEnvironmentVariable('Path', "$HOME\.local\bin;" + [Environment]::GetEnvironmentVariable('Path', 'User'), 'User')
chezmoi init --apply --depth=1 https://github.com/msageha/dotfiles.git
```

macOS / Linux で `skip_secrets=false` を選ぶときは、先に SSH 秘密鍵を 1Password に取り込んでおく ([SSH 秘密鍵](#ssh-秘密鍵))。

OS の設定も書き換わる。
macOS では Dock のアプリを決まったものだけに並べ直し、Finder やキーボード等の設定を変える。
command + space は入力ソースの切り替えに割り当て、Spotlight 検索と Finder の検索ウィンドウのショートカットは無効にする。
Windows では、`skip_windows_extras=false` のときに次を行う。
OneDrive・Copilot など既定で入る不要なアプリ (一覧は `install/windows/apps.ps1`) をアンインストールし、システムドライブで BitLocker が有効なら全ドライブの BitLocker を無効にする。
Recall (保存済みのスナップショットも消える)・Click to Do・ペイントとメモ帳の生成 AI をポリシーで無効にし、診断データを最小にして DiagTrack サービスを止め、広告 ID・アクティビティの履歴・おすすめの表示とアプリの自動導入も無効にする (ポリシーは Pro 以上で効き、診断データのオフは Enterprise / Education だけで、Pro では「必須」までになる)。
あわせて、配信の最適化による他の PC との更新ファイルの送受信、マウスの加速、固定キー等のショートカット、高速スタートアップを無効にし、長いパス (`LongPathsEnabled`) と `sudo` (inline モード) を有効にする (マシン全体の設定は、未設定の値があるときに UAC の確認が 1 回出る)。
コーディングエージェントが会話の履歴やログを書くディレクトリ (`%USERPROFILE%` 直下の `.claude`・`.codex`・`.gemini`・`.grok`) は、Windows Search の索引から外し、エクスプローラーやスタートメニューの検索に出さない (マシン全体のポリシーに書くので、未設定のときは UAC の確認が出る)。
別の PC から接続できるよう、リモートデスクトップ (RDP。Home 以外のエディション) と OpenSSH Server (`sshd`) を有効にする (未設定のときは UAC の確認が出る)。
どちらも受信を許可する Windows Firewall のルールは Domain / Private プロファイルに限るので、接続を受けるネットワークは「プライベート」にしておく。
`sshd` には公開鍵を配置せず認証の設定も変えないので、既定ではログインに Windows のパスワードを使う。
AC 電源では、操作が無くてもスリープ・休止状態に入らない (ふたを閉じたときの動作は変えない)。

初回は次の項目を聞かれる (macOS ではほかにコンピュータ名も聞かれる)。
既定はどれも `true` (最小構成) なので、手元の開発マシンでは `false` を選ぶ。
答えは `~/.config/chezmoi/chezmoi.toml` に保存される。変えるときはこのファイルを編集して `chezmoi apply` する。

| 項目                  | 対象 OS       | `true` のときに省くもの                                                                                                                              |
| --------------------- | ------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------- |
| `skip_cli_tools`      | macOS / Linux | CLI ツール (docker・gh・言語ランタイム等) とコーディングエージェント (本体と設定)                                                                    |
| `skip_gui_tools`      | macOS / Linux | GUI アプリ・フォント・アプリ設定・Ubuntu のシステム設定 (初回に `skip_cli_tools=true` を選ぶと聞かれずに `true`)                                     |
| `skip_secrets`        | macOS / Linux | 1Password からの age 秘密鍵・API キー・SSH 秘密鍵の取得 (初回に `skip_cli_tools=true` を選ぶと聞かれずに `true`)                                     |
| `skip_windows_extras` | Windows       | コーディングエージェント (本体と設定、MCP server を起動する Node.js)・GUI アプリ・PowerShell 7・システム設定 (mise とシェル補完は値によらず入らない) |

`skip_secrets` を後から `false` にしたときは、次で secret を取得する。

```sh
bash ~/.local/share/chezmoi/install/common/secrets.sh
```

Windows と `skip_cli_tools=true` の macOS / Linux では、[secret を手で取得する](#secret-を手で取得する) の手順で取得する。

適用が終わったら、新しいシェルを開く。
Windows では、配置した PowerShell プロファイルを読み込めるよう、一度だけ次を実行する (GPO で実行ポリシーが強制されている環境では変えられない)。

```powershell
Set-ExecutionPolicy -Scope CurrentUser -ExecutionPolicy RemoteSigned
```

使い捨てのコンテナなどでは `init --one-shot --promptDefaults` を使う。
質問をせずに既定値で答え、既存のファイルを確認なしに上書きして適用してから、source・chezmoi の設定・chezmoi 本体を削除する。

```sh
sh -c "$(curl -fsSL get.chezmoi.io)" -- -b "$HOME/.local/bin" init --one-shot --promptDefaults https://github.com/msageha/dotfiles.git
```

### 3. 手動で行う設定

- macOS の外付けキーボード: システム設定で Caps Lock → Control、Option → Command、Command → Option に入れ替える。
- Google 日本語入力の入力ソース (macOS で `skip_gui_tools=false` のとき): 適用の最後 (`skip_secrets=false` なら、`secrets.sh` が IME のユーザー辞書を置いた後) に開くシステム設定の「キーボード」で、「入力ソース」の「編集」から Google の「ひらがな」を追加し、macOS 標準の日本語入力を削除する (macOS がスクリプトからの登録を拒否する)。
- 日本語入力 (Ubuntu で `skip_gui_tools=false` のとき): 適用では `fcitx5-mozc` を入れるだけなので、入力方法を Fcitx 5 に切り替え、Fcitx 5 の入力メソッドに Mozc を追加する。
- IME のユーザー辞書: IME を使い始めた後に置かれた辞書は、OS を再起動すると読み込まれる。Windows では、適用で Google 日本語入力が既定になった後に age 秘密鍵を置くので、辞書を置いた適用の後に再起動する。
- VS Code: Custom CSS の拡張機能から `settings/common/vscode/styles.css` を読み込む。
- BetterTouchTool / Raycast / Stream Deck (macOS): 適用時に開く各アプリのダイアログで、設定を取り込む。
  ダイアログは設定ファイルが変わったときだけ開く。取り込み直すときは `~/.local/state/chezmoi/` の `btt-preset.sha256`・`raycast-config.sha256`・`streamdeck-profile.sha256` のうち対象のものを消し、`bash ~/.local/share/chezmoi/install/macos/app_settings.sh` を実行する (`chezmoi apply` では再実行されない)。
  初回の適用中に出る System Events の操作の許可も許可する (BetterTouchTool をログイン項目に登録するのに使う)。
- 個人アカウントの Claude Code / Codex を使うマシン (macOS / Linux): `claude-private` / `codex-private` は、既定の `claude` / `codex` と指示文・skill などを共有し、ログインとセッションの状態を分けて起動する。初回に、`claude-private` の中で `/login` を、`codex-private login` を実行して、個人アカウントでログインする。
- Sakana の fugu を Claude Code で使う: `claude-fugu` は `FUGU_API_KEY` で、`claude-fugu-cyber` は従量課金の `FUGU_PAYG_API_KEY` で fugu-cyber を使う Claude Code を起動する。
  鍵は起動したコマンドで決まり、起動後に `/model` でモデルを変えても切り替わらない。
  モデルを変えるときは、`/model` の picker で `s` を押す (`/model <name>` と picker の `Enter` は選んだモデルを `~/.claude/settings.json` に保存し、通常の `claude` も fugu のモデルで起動するようになる)。
  auto mode は Anthropic 以外の API では判定が得られずに操作を拒否することがあるので、どちらも Manual mode で始まる (許可済みでない操作は対話で確認し、`-p` では拒否する)。
  鍵が chezmoi data に無い環境には設定ファイルを配らず、コマンドは `Settings file not found` で止まる。後から鍵を外しても、配った設定ファイルは消えずに残る。
- Claude Code の画像生成 (nano-banana MCP。macOS で `skip_cli_tools=false` のとき): GCP project `mzk-sandbox` の Vertex AI を Application Default Credentials で呼び、生成した分だけ同 project に課金する。初回に `gcloud auth application-default login` を実行する。
  ローカルの入力画像は Claude Code を開いたディレクトリの中のファイルに限られ、保存先 (`output_directory`) はそのディレクトリからの相対パスで指定する。URL の入力 (`gs://`・`http(s)://`) と GCS への保存 (`gcs_bucket_uri`) は Claude Code の hook が止める。
- 変更を push するマシン: SSH 秘密鍵を置いた後に、remote を SSH に切り替える。

  ```sh
  git -C ~/.local/share/chezmoi remote set-url origin git@github.com:msageha/dotfiles.git
  ```

## 日常の操作

```sh
chezmoi update  # リポジトリの変更を pull して適用する
chezmoi apply   # ~/.local/share/chezmoi の変更を適用する
```

設定は `home/` 以下の source を編集する (適用先を直接編集しても、次の apply で上書きされる)。
`chezmoi edit` / `chezmoi add` は、commit と push まで自動で行う。
暗号化したファイルは、age 秘密鍵がある環境で `chezmoi edit` で編集する。

IME のユーザー辞書は、age 秘密鍵がある macOS・Ubuntu (`skip_gui_tools=false`) と Windows (`skip_windows_extras=false`) に、辞書のファイルがまだ無いときだけ置く (登録済みの単語を上書きしないため)。
読み込むのは、macOS と Windows では Google 日本語入力、Ubuntu では Mozc (`fcitx5-mozc`)。
単語を足すときは、macOS の Google 日本語入力に登録してから、次を実行してリポジトリに取り込む。

```sh
mise -C ~/.local/share/chezmoi run encrypt-google-ime
```

## secret の扱い

secret はどれも 1Password を起点に、次の経路で置かれる (`secrets.sh` は 3 つとも行う)。

```mermaid
flowchart LR
    op[1Password]
    op -- age 秘密鍵 --> key["~/.config/chezmoi/key.txt"]
    key -- chezmoi apply が復号 --> enc["暗号化した設定 (SSH ホスト定義・業務用 Git 設定等)"]
    op -- age 秘密鍵 --> fnox["fnox (fnox.toml の API キーを復号)"]
    fnox -- "環境変数 (chezmoi apply --init)" --> data["chezmoi.toml の data.apiKeys"]
    data --> tools[各ツールの設定ファイル]
    op -- "SSH Key item (apply-ssh-keys)" --> ssh["~/.ssh (Windows を除く)"]
```

### API キー

API キーは `fnox.toml` に暗号化して置き、`chezmoi.toml` と、キーを使う各ツールの設定ファイルに展開する。
空のキーを使う設定は認証なしで展開する (`~/.netrc` は、キーが空なら既存のファイルを残す)。

| 環境変数               | 用途                                                                                                |
| ---------------------- | --------------------------------------------------------------------------------------------------- |
| `GOOGLE_MAP_API_KEY`   | maps-grounding-lite MCP ([Google Cloud Console](https://console.cloud.google.com/apis/credentials)) |
| `FUGU_API_KEY`         | Codex の Sakana プロバイダと `claude-fugu`                                                          |
| `FUGU_PAYG_API_KEY`    | Codex の `fugu-cyber` プロファイル (Sakana PAYG プロバイダ) と `claude-fugu-cyber`                  |
| `SONATYPE_GUIDE_TOKEN` | Claude Code の sonatype-guide plugin                                                                |
| `TAKUMI_GUARD_API_KEY` | Takumi Guard (下記) の token。空なら匿名で使う                                                      |

悪性パッケージを遮断する [Takumi Guard](https://shisho.dev/docs/ja/t/guard/) 経由でパッケージを取得する。
macOS / Linux では Go (`GOPROXY`) はどの構成でも、npm / pip / uv / cargo は `skip_cli_tools=false` のときだけ設定する。Windows では `skip_windows_extras=false` のときに npm と cargo を設定する。

- Go は Takumi Guard から取得できないものを直接取りに行かないので、private module は `go env -w GOPRIVATE=<pattern>` で設定する (apply は `go env -w` で足した設定を残す)。
- cargo は crates.io を Takumi Guard に置き換え (Takumi Guard から取得できなければ crates.io へ行かずに失敗する)、token を `~/.cargo/credentials.toml` に置く。Rust 1.74 より前の cargo は token を送れず、crate の解決が失敗する。
- 旧名の `~/.cargo/config` / `~/.cargo/credentials` があると、cargo は `.toml` の付く方を読まないので、中身を移して消す。
- `cargo vendor` は既定で置き換えを無視して crates.io から取るので、`--respect-source-config` を付ける。`cargo search` / `cargo publish` など crates.io の API を使うコマンドには `--registry crates-io` を付ける。

公開から 7 日 (`home/.chezmoidata.toml` の `packages.minimumReleaseAgeDays`) 経っていない版を入れない猶予も設定する。npm / pnpm / pip / uv / cargo は `skip_cli_tools=false` のときだけ (Windows では npm と cargo を `skip_windows_extras=false` のときに)、mise は `skip_cli_tools` によらず global の設定に入れる。

- npm・uv・cargo は、lockfile にある版はそのまま使い、新しく解決する版にだけ猶予をかける。cargo は Rust 1.100 以降が読む。`cargo install` は、入れる crate の版には猶予をかけず、Cargo.lock を同梱しない crate の依存の解決にだけかける。uv の猶予は Takumi Guard の index から取る package にだけかかる (プロジェクトが指定した別の index には効かない)。
- mise は、`latest` や `node = "26"` のような版の解決にだけ猶予をかけ、exact version の指定と `mise.lock` にある版には効かない。公開日時を返さない backend の版にも効かない。
- pnpm は、lockfile に猶予中の版があると install を止める。
- pip は index ごとに猶予を外せず、公開日時を返さない index (private registry 等) では install が止まる。日数の形式は pip 26.1 以降が読み、pip 26.0 は `install` や `list` などがエラーで止まる (それより前の pip は設定を無視する)。
- npm・pnpm・cargo の猶予は registry が返す公開日時で判定するので、公開日時を返さない registry (private registry 等) の package には効かない。
- 猶予中の版がすぐ要るとき、npm はその実行に `--min-release-age=0`、pip は `--uploaded-prior-to P0D` を付け、mise は `MISE_MINIMUM_RELEASE_AGE=0s` を環境変数で渡す。pnpm と uv では、その実行だけ外しても次の install や lock で止まるか版が戻るので、プロジェクトに例外を書く (pnpm は `pnpm-workspace.yaml` の `minimumReleaseAgeExclude` に `- "<package>"`、uv は `pyproject.toml` の `[tool.uv.exclude-newer-package]` に `"<package>" = false`)。
- Go の `go` コマンドには猶予の設定が無いので設定しない。

猶予のほかに、npm と pnpm で次の制限を設定する。

- npm は git と URL の依存を直接依存にだけ許す (`allow-git=root` / `allow-remote=root`)。これらは registry を経ないので、Takumi Guard の検査も猶予も効かない。tarball を registry の URL の配下以外 (別のホストや別のパス) から配る registry では、その registry の推移的依存も止まる。`allow-git` は npm 11.9 以降、`allow-remote` は 11.15 以降が読む。それより前の npm は設定を無視し、11.2 以降は Unknown user config の警告を出す。
- pnpm は、以前の版にあった trusted publishing / provenance が無い版を拒否する (`trustPolicy: no-downgrade`)。lockfile にある版も対象で、該当する版を含むプロジェクトは install が止まる。正当な理由で失った package は、プロジェクトの `pnpm-workspace.yaml` の `trustPolicyExclude` に `- "<package>@<version>"` を書いて外す。

コーディングエージェントの CLI (Claude Code / Codex / Antigravity) と、Linux で入れる mise 本体は、`home/.chezmoidata.toml` で版を固定し、Renovate が公開から 7 日経った版に上げる。CLI の自己更新は止めているので、`claude update` などで上げず、Renovate の PR を待つ。macOS / Linux では CLI を mise で入れる。

### SSH 秘密鍵

`~/.ssh` の鍵は、1Password から取得してファイルとして置く (1Password の SSH agent を使えない環境でも使うため)。
Windows には置かない (chezmoi が NTFS の権限を絞れないため)。
鍵を足すときは、次の 3 つを行う。

1. 1Password アプリで、`home/.chezmoidata.toml` の `[ssh_keys]` の `vault` に SSH Key item として取り込む (passphrase は外れる)。
2. `[ssh_keys.items]` に、`~/.ssh` からの相対パスと item 名を足す。
3. `home/private_dot_ssh/` に、秘密鍵 (`private_<dir>/private_<name>.tmpl`) と公開鍵 (`private_<dir>/<name>.pub.tmpl`) の template を既存の鍵から複製する。中身はどの鍵も同じ。

鍵のファイルを改名するときは、そのパスを参照する SSH と Git の設定も直す (`config.local` など暗号化したファイルの参照は、リポジトリの検索では見つからない)。
各マシンでは、次のタスクで新しい名前の鍵を置いてから、`chezmoi apply` で設定を反映する。古い名前の鍵は残るので、不要なら手で消す。

鍵は `secrets.sh` か次のタスクでだけ置かれる。1Password 側で鍵を変えたときも、これを実行し直す。

```sh
mise -C ~/.local/share/chezmoi run apply-ssh-keys
```

置き換える鍵が chezmoi の書いた内容から変わっている (chezmoi が書いていない鍵を含む) と、何も表示せずに exit 1 で止まる。
対象を確かめ、上書きしてよければ `--force` を付ける。

```sh
chezmoi status --override-data '{"apply_ssh_keys": true}' ~/.ssh
mise -C ~/.local/share/chezmoi run apply-ssh-keys -- --force
```

`apply_ssh_keys` は `chezmoi.toml` に書かない (通常の操作でも 1Password を呼ぶようになる)。
これを付けた `chezmoi diff` / `chezmoi apply --verbose` は、秘密鍵を平文で表示する。

### secret を手で取得する

`secrets.sh` を使えない Windows と `skip_cli_tools=true` の macOS / Linux では、次を 1 つのシェルで順に実行する (サインインの session token は環境変数で渡るため)。
Windows ではこのリポジトリが 1Password CLI (`op`) と `fnox` を入れないので、先に入れておく (`fnox` は API キーを入れるときだけ使う)。

```sh
# op が無い macOS / Linux の場合 (以降もこのディレクトリで実行する)
cd ~/.local/share/chezmoi && mise trust && mise install

# CLI にアカウントを登録していなければ、op signin の代わりに op account add --signin を使う
eval "$(op signin)"               # bash / zsh / fish
Invoke-Expression "$(op signin)"  # PowerShell

# PowerShell では mkdir -p の代わりに New-Item -ItemType Directory -Force
mkdir -p ~/.config/chezmoi
op read --out-file ~/.config/chezmoi/key.txt --file-mode 0600 'op://Private/age-identity/password'
chezmoi apply

# Windows (skip_windows_extras=false) の場合、API キーを入れる
fnox --config "$HOME/.local/share/chezmoi/fnox.toml" exec -- chezmoi apply --init

# macOS / Linux の場合、SSH 秘密鍵を置く
mise -C ~/.local/share/chezmoi run apply-ssh-keys
```

## Docker

この dotfiles を適用したイメージを、リポジトリのディレクトリでビルドできる (Docker と、ログイン済みの `gh` が要る)。
バリアントごとに `build-<tag>` タスクがあり、`mise tasks` で一覧できる (`-min` と `alpine` は CLI ツールも省く最小構成)。

```sh
mise run build-ubuntu
docker container run -it msageha/dotfiles:ubuntu
```

Docker Hub の `msageha/dotfiles` へは、イメージの内容に効く変更が main に merge されると、CD が全バリアントを amd64 / arm64 (GPU は amd64 のみ) で公開する。

## 開発

```sh
mise trust
mise install         # 開発ツールの導入と git hook の登録
mise run pre-commit  # lint / format
mise run pre-push    # 管理対象のテンプレートの描画と、apply に依存しないテスト
mise run test        # 全テスト (適用後の $HOME の検査を含む)
```

LLM エージェントの指示文を編集するときは、先に `docs/agent-instructions.md` を読む。
AI coding agent から起動されたシェルでは、editor・pager・対話 prompt を止める (`docs/agent-shell.md`)。

## 構成

```
.
├── home/                  # chezmoi の source root (.chezmoiroot)
│   ├── .chezmoi.toml.tmpl # 初回の質問と age の公開鍵
│   ├── .chezmoidata.toml  # テンプレートが共有するデータ (SSH 鍵の一覧・MCP の版等)
│   ├── .chezmoiignore     # OS・skip_*・age 秘密鍵の有無で適用対象を絞る
│   ├── .chezmoiscripts/   # 適用時に走るスクリプト (install/ を include する)
│   └── modify_*           # 既存ファイルの一部だけを管理する
├── install/               # OS 別のインストールスクリプト
├── settings/              # home/ の外に置くアプリ設定 (IME 辞書・Raycast・BetterTouchTool 等)
├── docker/                # Docker イメージの定義
├── docs/                  # Agent が使うシェルと、LLM エージェント指示文の配り方
└── AGENTS.md / CLAUDE.md  # このリポジトリで作業する LLM エージェント向けの規約
```

## ライセンス

Copyright (C) 2026 Mizuki Sango (msageha)

[AGPL-3.0-only](LICENSE) で公開する。配布するときは、著作権表示を残し、受け取る人にソースコードを同じライセンスで提供する必要がある。改変版をネットワーク越しに使わせるときも、使う人にソースコードを同じように提供する必要がある。

次のものは対象外。

- `home/dot_claude/skills/gws-*`: [googleworkspace/cli](https://github.com/googleworkspace/cli) の skill を元に書き換えたもので、元と同じ [Apache-2.0](LICENSES/Apache-2.0.txt) に従う。
- `settings/common/icon.png` と、`settings/macos/` のアプリの設定に含まれるアイコン: 第三者の画像を含むことがあり、利用を許諾しない。
