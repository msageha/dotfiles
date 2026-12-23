# shellcheck shell=sh
# 一時ディレクトリの下の、名前を挙げた対象だけを消す rm は、rm-temp へ置き換えて検査から外す。対象が 1 つでも外れる rm は置き換えない。
# 外すと消す範囲が読めないので、次のものは置き換えない: 一時ディレクトリそのもの (/tmp/claude と /tmp/claude-<uid> はほかの session と
# 共有する。それに一致しうる `/tmp/c*` のような glob も含む)・記号で始まる名前・`.` と `..`・変数や波括弧やコマンド置換を含むもの・
# 末尾が `/` のもの (symlink だとリンク先まで消える)。途中に symlink を挟むパスは、文字列からは見分けられないので通る
# 置き換えは引用符を外す前に行う。外した後だと、引用符の中の `;` や `&` をコマンドの区切りと取り違え、その後ろの対象を見落とす。
# 対象の直後の引用符は、後ろが (redirect を挟んで) 行末か区切りなら、引用符で囲んだスクリプト (`ssh <host> '…; rm …'` 等) の終わりとみなす
INPUT=$(cat)
# mise の shim の jq は、cwd の mise.toml を trust していないと失敗する
cd /
CMD=$(printf '%s' "$INPUT" | jq -r '
  def name: "[^\\s;&|()<>{}$\\\\/\\x60\"\u0027]";
  def shared: "(?i:claude(?:-\\d+)?)(?!" + name + ")|(?i:c(?:l(?:a(?:u(?:d(?:e(?:-\\d*)?)?)?)?)?)?)[*?\\[]";
  def root: "(?:/private)?(?:/tmp/+claude(?:-\\d+)?/+|/tmp/+(?!" + shared + ")|/var/folders/[\\w*]+/[\\w*]+/T/+)";
  def not_dots: "(?!\\.(?:[.*?\\[]|(?!" + name + ")))";
  def target: root + not_dots + "[\\w.]" + name + "*(?:/+" + not_dots + name + "+)*";
  def redirect: "[ \\t]*(?:\\d?>{1,2}[ \\t]*(?:&\\d+|/dev/null)|&>{1,2}[ \\t]*/dev/null)";
  .tool_input.command
  | gsub("(?<![\\w./-])rm(?:[ \\t]+-[\\w=-]+)+(?:[ \\t]+(?<q>[\"\u0027]?)" + target + "\\k<q>)+(?:" + redirect + ")*(?=[ \\t]*(?:$|[\\n;|)]|&(?!>))|[ \\t]+#|[\"\u0027]+(?:[ \\t]+(?:\\d?|&)>{1,2}[ \\t]*[^\\s;|()<>]+)*[ \\t]*(?:$|(?:\\n|[;|&]{1,2})(?![;|&\"\u0027])))"; "rm-temp")
  | split("\"") | join("") | split("\u0027") | join("")
') || {
  echo "BLOCKED: jq failed, so the command was not checked" >&2
  exit 2
}
if printf '%s\n' "$CMD" | grep -iE '(^|[;&|(`])[[:space:]]*(((sudo|env|nohup|time|nice|command|exec|xargs|timeout)([[:space:]]+(-{1,2}[^[:space:]]+|[0-9]+(\.[0-9]+)?[smhd]?))*|[A-Za-z_][A-Za-z0-9_]*=[^[:space:]]*)[[:space:]]+)*(([^;&|[:space:]]*/)?rm[[:space:]]+(-{1,2}[[:alnum:]=-]+[[:space:]]+)*(-[[:alpha:]]*r[[:alpha:]]*|--recursive)([[:space:]]+-{1,2}[[:alnum:]=-]+)*[[:space:]]+(/|~|\$HOME|\*|\.\.?(/|[[:space:]]|$))|git[[:space:]]+reset[[:space:]]+--hard|git[[:space:]]+push[[:space:]]+(([^;&|]|>&|&>|\$\([^()]*\))*[[:space:]])?(-f|--force)([[:space:];&|()<>]|$)|git[[:space:]]+clean[[:space:]]+(-{1,2}[[:alnum:]-]+[[:space:]]+)*(-[[:alpha:]]*f[[:alpha:]]*|--force)|chmod[[:space:]]+(-[[:alpha:]]+[[:space:]]+)*0?(777|000)([[:space:]]|/|$)|killall[[:space:]]+(finder|dock|systemuiserver|windowserver|loginwindow|kernel_task|launchd|cfprefsd)|(mysql|psql|mariadb|sqlite3|mysqlsh)[[:space:]].*drop[[:space:]]+(table|database)|dropdb([[:space:]]|$))' >/dev/null; then
  echo "BLOCKED: Dangerous command: $CMD" >&2
  exit 2
fi
