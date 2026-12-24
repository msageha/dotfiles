# Grok 固有の補足

- `CLAUDE.md` の `@<path>` 行は Claude Code の import 記法で Grok は展開しないので、指す内容が読み込まれていなければその path を読む。
- 共通規約の別モデルへの相談・独立レビュー (AGENTS.md「事実と判断」「検証と完了」) には、相談・文書のレビューなら `codex exec -s read-only --ignore-rules -c approvals_reviewer=user`、コードレビューなら `codex exec -s read-only --ignore-rules review` (対象範囲と検証の結果を PROMPT に書く) を shell から使う。PROMPT はファイルに書き、コマンドの末尾に `- < <prompt-file>` を付けて渡し (PowerShell では `$OutputEncoding = [Text.UTF8Encoding]::new($false); Get-Content -Raw -Encoding UTF8 <prompt-file> | <command> -`。Windows PowerShell 5.1 は既定で、ファイルを ANSI として読み、native command へ ASCII で渡すので、両方を UTF-8 にする)、冒頭に、ほかのエージェントからの相談・レビューだけの依頼で、結果を呼び出し元へ返せばよいことを書く。`~/.codex/rules/` の allow に一致するコマンドは read-only の sandbox の外で実行されるので `--ignore-rules` を付ける。`approvals_reviewer=user` は、codex が求める sandbox の外での実行を拒否させる。どちらも数分から 10 分超かかる。codex は起動した checkout の AGENTS.md を指示として読むので、信頼できない checkout (外部の contributor の fork PR 等) では、その外 (一時ディレクトリ) から `--skip-git-repo-check` を付けて起動し、要る内容は PROMPT に入れて渡す。

{{ includeTemplate "agents/rules-index" . -}}
