# 承認の要らないホスト (mzk-*) への ssh だけなら何も返さず、それ以外の ssh が 1 つでもあれば承認を求める。
# ドットを含む名前は、mzk- で始まる外部のドメインでありうるので、承認を求める側に入れる。
# 接続先を変える・手元でコマンドを動かす・手元への経路や鍵を接続先に渡す option があるので、そうでないと分かっているものだけを通し、
# ほかの option (-J・-F・-R・-A・-o ProxyCommand 等) が付いた呼び出しは、ホストによらず承認を求める。
# 引用符を外して照合するので、`|` は前か後ろに空白があるか、`||` のときだけ pipe とみなす (検索の正規表現の `scp|ssh` と区別する)。
# settings の `if` では絞り込まない。`if` は `timeout 5 ssh …` や `/usr/bin/ssh …` で hook を動かさず、承認が抜ける
def flags: "[46CGNTfnqtv]";
def value: "[^\\s;&|()<>`]+";
def keys: "(?i:BatchMode|ConnectTimeout|ConnectionAttempts|ExitOnForwardFailure|LogLevel|ServerAliveCountMax|ServerAliveInterval)";
def option:
  "[ \\t]+-(?:" + flags + "+|" + flags + "*(?:[Lilp][ \\t]*" + value + "|o[ \\t]*" + keys + "(?:[ \\t]*=[ \\t]*|[ \\t]+)" + value + "))(?=[\\s;&|()<>`]|$)";
def known:
  "(?<![\\w./@-])ssh(?:" + option + ")*[ \\t]+(?:[\\w.-]+@)?mzk-[\\w-]+(?:" + option + ")*(?=[ \\t]*(?:$|[\\n;&|()<>`])|[ \\t]+[^-\\s])";
def wrapper:
  "(?:sudo|env|nohup|time|nice|command(?![ \\t]+-[vV])|builtin|exec|xargs|g?timeout|stdbuf|noglob)(?:[ \\t]+(?:-\\S+(?:[ \\t]+(?!ssh[ \\t])[^-\\s\\d;&|()<>]\\S*)?|[\\d$]\\S*))*";
def shell: "(?:eval|(?:sh|bash|zsh)(?:[ \\t]+-(?:[\\w-]*o[ \\t]+\\w+|\\S+))*)";
def prefix: "(?:do|then|else|elif|if|while|until|!|" + wrapper + "|" + shell + "|[A-Za-z_]\\w*=\\S*)[ \\t]+";
def any_ssh:
  "(?:^|[\\n;&(){}`]|\\|(?:\\||(?=[ \\t]))|(?<=[ \\t])\\|(?=ssh[ \\t]\\S))[ \\t]*(?:" + prefix + ")*\\\\?(?:[^\\s;&|()<>{}=`]*/)?ssh[ \\t]+(?![;&|)])[!-~]";

.tool_input.command
| select(contains("ssh"))
| split("\\\n") | join("")
# 代入の値にある空白や ; は、引用符を外すと区切りに見えるので、値を x に置き換える。閉じの引用符を値の始まりと取り違えないよう、
# ほかの引用も対で読む。値の中のコマンド置換は実行されるので残す
| gsub("(?<name>\\w=)?(?<value>\"(?:[^\"\\\\]|\\\\.)*\"|'[^']*')"; if .name and (.value | test("\\$\\(|`") | not) then .name + "x" else (.name // "") + .value end)
| split("\"") | join("") | split("'") | join("")
| select(gsub(known; ";") | test(any_ssh))
| {hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "ask", permissionDecisionReason: "Only ssh to mzk-* (a name without dots) runs without approval, and only with options known to be harmless."}}
