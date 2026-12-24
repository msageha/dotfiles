@~/.config/agents/AGENTS.md

# Claude Code 固有の補足

- `~/.claude/rules/` の `paths` を持つ rule が自動で読み込まれるのは、primary working directory の下で `paths` に一致するファイルを読み書きした時点だけ (その外のファイル、diff だけで見るファイル、`sed -i` 等の shell で書き換えるファイルでは読み込まれず、新規のファイルでは書き込んだ後になる)。そうした対象では、手を付ける前に `~/.claude/rules/` と project の `.claude/rules/` から、`paths` が対象に一致する rule と `paths` の無い rule を読む。
- worktree は `git worktree add` で `.worktrees/<name>` に作り、`EnterWorktree` に `path` を渡して入る (入ると、sandbox の中からその worktree に commit できる)。入っている間は、起動元の checkout と `.worktrees/` の別の worktree への編集、起動元へ向けた git (`git -C`・`cd` してからの git) が止められるので、起動元の変更を写すなら入る前に済ませる。片付けるときと、別の作業場所 (起動元の checkout・別の worktree) で作業を始めるときは、ユーザーに頼まれていなくても、先に `ExitWorktree` の `action: "keep"` で起動元へ戻る。
- worktree に入るときは、ユーザーの承認が要る (allow では省けない)。background session・サブエージェントと、入れなかったとき (承認されない・承認に答える人がいない `claude -p` 等) は、入らずに worktree の中のファイルを編集する。
- `curl`・`wget`・`set`・`env`・`printenv`・`nc`・`crontab`・`sudo` 等で始まるコマンドは、環境によって拒否される (`;`・`&&`・`|`・改行の後も同じで、`set -o pipefail` や `set -- $x` も当たる)。理由の付かない「has been denied」がこれで、user settings の allow でもチャットでの許可でも通らない。GitHub は `gh api`、Web は WebFetch で読み、WebFetch が届かない localhost へのリクエストは、`curl` ではなくプロジェクトの言語の HTTP クライアントか MCP のブラウザで送る。出力を絞るときは pipe にせず `<command> > <file> 2>&1` で受けてから読み (pipe は失敗の exit code を隠す)、環境変数は `VAR=x <command>` の形で渡す。
- 前項のコマンド名による拒否を除き、拒否の理由になった動作 (取得・送信・削除等) を、別の言語や別名でやり直さない。確かめたいことは、その動作を含まない別の手段 (取得済みのツール、同じ設定で動く別のリポジトリや過去の run の記録) を先に試す。それで足りない操作は、auto mode の判定による拒否なら、操作と対象を名指しした承認をユーザーに求め、得たら同じ操作をやり直す。それでも通らないときと、ほかの拒否では、`! <command>` (複数なら 1 本のスクリプトにまとめて `! bash <path>`) での実行を頼む。同じ種類の操作が止まり続けるなら、絞った allow を user settings (chezmoi の source) に足すことを提案する。auto mode では代わりに、ユーザーが `claude` の session の `/permissions` で `autoMode` に足すことを提案する (書き方は rule の `claude-settings.md`)。
- 一時ファイルは作業ごとに `${TMPDIR:-/tmp}/<name>` の 1 つのディレクトリにまとめ、終わったらそのディレクトリを消す。sandbox の中と外では `$TMPDIR` が別の場所を指すので、またいで使うファイルは絶対パスで渡し、作った側で消す。
- 数分を超える処理をバックグラウンドで流すときは、止まった処理は完了の通知を出さないので、段階の切り替わりと失敗を知らせる Monitor を一緒に始める。
- ユーザーが会話で教えた、次の session でも要る環境の事実 (SSH の接続先・本番の稼働場所・反映のコマンド等。secret を除く) は、その project の memory に残し、聞く前に memory を見る。`ssh` は、`mzk-*` (ドットの無い名前) のホスト名を直接書き、経路・agent 転送・host key の確認を変える option (`-J`・`-A`・`-o StrictHostKeyChecking` 等) を付けない形だけが、承認なしで動く (Windows を除く)。ほかの `ssh` と、すべての `scp` は呼び出しごとに承認を求めるので、要る確認を 1 回の呼び出しにまとめる。

## サブエージェント

- review / security / deps skill は呼んだターンの残りで Edit / Write が外れるので、その結果を返してターンを終えるときだけ使う。
- `model` / `effort` は、定義でモデルを固定していない汎用サブエージェント (general-purpose / Explore) にだけ渡す。探索のように誤っても影響の小さい作業なら sonnet 級と低めの effort、レビュー・セキュリティなど誤りが高くつく作業なら opus / fable 級と xhigh を指定する。
- Explore と Plan は共通規約もこのファイルも読まないので、守らせる規約 (secret の扱い等) は依頼文に書く。

## codex

AGENTS.md の別モデルへの相談と独立レビューには codex CLI を使う。plugin 経由 (`codex:codex-rescue` 等) では `--ignore-rules` を付けられないので、Bash から次を使う。

- 相談・文書のレビューは `codex exec -s read-only --ignore-rules -c approvals_reviewer=user`、コードレビューは `codex exec -s read-only --ignore-rules review` (対象範囲と検証の結果は PROMPT に書く。`--uncommitted` / `--base` / `--commit` とは併用できない)。PROMPT はファイルに書き、コマンドの末尾に `- < <prompt-file>` を付けて渡す。codex 自身の sandbox は Claude の sandbox の中では失敗するので、その外で実行する。どちらも数分から 10 分超かかるので、バックグラウンドで流し、exit code が 0 で、見た範囲が対象と合うことを確かめてから結果を使う。
- PROMPT の冒頭に、ほかのエージェントからの相談・レビューだけの依頼で、結果を呼び出し元へ返せばよいことを書く。`review` は、既定では変更が入れた不具合だけを挙げ、Web も検索できないので、PR の目的が扱うコードの既存の不備も求めることと、判断に要る外部仕様の要点も書く。
- `--ignore-rules` と `approvals_reviewer=user` が無いと、read-only のはずの codex が、`~/.codex/rules/` の allow に一致するコマンドや、自動レビューが承認したコマンドを sandbox の外で実行する (`review` は承認を求めないので、`approvals_reviewer` は要らない)。skill の手順にある `codex exec` にも付け、`--ignore-rules` を受け付けない top-level の `codex review` は使わない。
- read-only でも読み取りは止まらず、読んだ内容は提供元へ送られるので、PROMPT に、読んでよい範囲 (対象のリポジトリ等) と、読まない対象 (別のリポジトリ、secret や接続情報を含む設定) を書く。
- codex は、起動した checkout の AGENTS.md を指示として読む。信頼できない checkout (外部の contributor の fork PR 等) では、その外 (一時ディレクトリ) から `--skip-git-repo-check` を付けて起動し、要る内容は PROMPT に入れて渡す。
