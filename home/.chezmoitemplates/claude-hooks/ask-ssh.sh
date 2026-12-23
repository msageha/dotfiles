# shellcheck shell=sh
# 承認の要らないホスト (mzk-*・parents-*・parents_*) への ssh だけなら何も返さず、それ以外の ssh が 1 つでもあれば承認を求める。
# 接続先を変える・手元でコマンドを動かす・手元への経路や鍵を接続先に渡す option があるので、そうでないと分かっているものだけを通し、
# ほかの option (-J・-F・-R・-A・-o ProxyCommand 等) が付いた呼び出しは、ホストによらず承認を求める。
# 引用符を外して照合するので、`|` は後ろに空白か `|` が続くときだけ pipe とみなす (検索の正規表現の `scp|ssh` と区別する)。
# settings の `if` では絞り込まない。`if` の照合は best-effort で、`/usr/bin/ssh` のような形では hook が動かず、承認が抜ける
INPUT=$(cat)
case $INPUT in *ssh*) ;; *) exit 0 ;; esac
# mise の shim の jq は、cwd の mise.toml を trust していないと失敗する
cd /
printf '%s' "$INPUT" | jq -c '
  def flags: "[46CGNTfnqtv]";
  def value: "[^\\s;&|()<>\\x60]+";
  def keys: "(?i:BatchMode|ConnectTimeout|ConnectionAttempts|ExitOnForwardFailure|LogLevel|ServerAliveCountMax|ServerAliveInterval)";
  def option: "[ \\t]+-(?:" + flags + "+|" + flags + "*(?:[Lilp][ \\t]*" + value + "|o[ \\t]*" + keys + "(?:[ \\t]*=[ \\t]*|[ \\t]+)" + value + "))(?=[\\s;&|()<>\\x60]|$)";
  def known: "(?<![\\w./@-])ssh(?:" + option + ")*[ \\t]+(?:[\\w.-]+@)?(?:mzk-|parents[-_])[\\w.-]+(?:" + option + ")*(?=[ \\t]*(?:$|[\\n;&|()<>\\x60])|[ \\t]+[^-\\s])";
  def wrapper: "(?:sudo|env|nohup|time|nice|command(?![ \\t]+-[vV])|builtin|exec|xargs|timeout|stdbuf|noglob)(?:[ \\t]+(?:-\\S+(?:[ \\t]+(?!ssh[ \\t])[^-\\s\\d;&|()<>]\\S*)?|\\d\\S*))*";
  def prefix: "(?:do|then|else|elif|if|while|until|!|" + wrapper + "|[A-Za-z_]\\w*=\\S*)[ \\t]+";
  def any: "(?:^|[\\n;&(){}\\x60]|\\|(?:\\||(?=[ \\t])))[ \\t]*(?:" + prefix + ")*(?:[^\\s;&|()<>{}=\\x60]*/)?ssh[ \\t]+(?![;&|)])[!-~]";
  .tool_input.command
  | split("\"") | join("") | split("\u0027") | join("") | split("\\\n") | join("")
  | if gsub(known; ";") | test(any) then
      {hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "ask", permissionDecisionReason: "Only ssh to mzk-*, parents-* and parents_* runs without approval, and only with options known to be harmless."}}
    else empty end
'
