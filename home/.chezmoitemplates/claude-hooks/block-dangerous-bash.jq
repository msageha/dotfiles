# 戻せない操作と影響の広い操作を止め、理由と代わりの書き方を agent に返す。コマンドの文字列だけを見るので、変数の中身や、
# 別のスクリプトの中の操作は見分けられない

# 一時ディレクトリの下の、名前を挙げた対象。消す範囲が文字列から決まらないものは含めない: 一時ディレクトリそのもの (/tmp/claude と
# /tmp/claude-<uid> も。ほかの session と共有する)・`.` と `..`・変数か波括弧か glob を含むもの・末尾が / のもの (symlink だと
# リンク先まで消える)。途中に symlink を挟むパスは見分けられない
def name: "[^\\s;&|()<>{}$*?\\[\\\\/`\"']";
def root: "(?:/private)?(?:/tmp/+claude(?:-\\d+)?/+|/tmp/+(?!(?i:claude(?:-\\d+)?)(?!" + name + "))|/var/folders/\\w+/\\w+/T/+)";
def not_dots: "(?!\\.\\.?(?!" + name + "))";
def temporary_path:
  "(?<=[ \\t])(?<q>[\"']?)" + root + not_dots + "[\\w.]" + name + "*(?:/+" + not_dots + name + "+)*\\k<q>(?=[\"']*(?:[\\s;&|()<>]|$))";

# コマンドの始まり。前に、シェルの予約語、別のコマンドを起動するコマンド、環境変数の代入が付きうる
def start:
  "(?:^|[\\n;&|()`])[ \\t]*(?:(?:do|then|else|elif|if|while|until|!|\\{|(?:sudo|env|nohup|time|nice|command|exec|xargs|timeout)(?:[ \\t]+(?:-[uI][ \\t]+[^\\s-]\\S*|-\\S+|\\d+(?:\\.\\d+)?[smhd]?))*|[a-z_]\\w*=[^\\s;&|()`]*)[ \\t]+)*\\\\?";
def git: "git(?:[ \\t]+(?:-c[ \\t]+[^\\s;&|()<>-][^\\s;&|()<>]*|--?[\\w-]+(?:=[^\\s;&|()<>]+)?))*[ \\t]+";

def rules:
  [ "(?:[^;&|()`\\s]*/)?rm(?>(?:[ \\t]+-[\\w=-]+)*?[ \\t]+(?:-[a-z]*r[a-z]*|--recursive)(?=[ \\t]))(?:[ \\t]+(?!#)(?>[^\\s;&|()<>]+))*?[ \\t]+(?:/|~|\\$\\{?HOME|\\*|\\.\\.?(?=[/\\s;&|()<>]|$)|\\{(?:[^\\s{}]*,)?[/~])",
    "Recursive rm is blocked when a target is an absolute path, ~, $HOME, *, . or .. . Paths under a temporary directory are fine when each one is written out (/tmp/<name>; no space, variable, brace, glob or trailing slash), and so are names inside the current project (build, not ./build). Do not rewrite the command to reach another target; ask the user to run it with `! <command>`." ],
  [ git + "reset(?:[ \\t]+[^\\s;&|()<>]+)*?[ \\t]+--hard(?=[\\s;&|()<>]|$)",
    "git reset --hard discards uncommitted changes for good. Use git reset --keep, which stops instead of overwriting them, or ask the user to run it with `! <command>`." ],
  [ git + "push[ \\t]+(?:(?>\\$\\([^()]*\\)|>&|&>|[^;&|\\n])*[ \\t])?(?:-[a-z]*f[a-z]*|--force|\\+[^\\s;&|()<>]+)(?=[\\s;&|()<>]|$)",
    "git push --force can overwrite commits you have not seen. When a force push is allowed, use --force-with-lease=<branch>:<sha>." ],
  [ git + "clean(?:[ \\t]+-[\\w-]+)*?[ \\t]+(?:-[a-z]*f|--force)",
    "git clean -f deletes untracked files, which git cannot restore. Delete the files you created by name, or ask the user to run it with `! <command>`." ],
  [ "chmod(?:[ \\t]+-[a-z]+)*[ \\t]+0?(?:777|000)(?:\\s|/|$)",
    "chmod 777 opens the target to every user, and chmod 000 locks its owner out. Change only the bits that are needed." ],
  [ "killall[ \\t]+(?:finder|dock|systemuiserver|windowserver|loginwindow|kernel_task|launchd|cfprefsd)",
    "This ends a macOS system process. Ask the user to run it with `! <command>`." ],
  [ "(?:mysql|psql|mariadb|sqlite3|mysqlsh)[ \\t].*drop[ \\t]+(?:table|database)|dropdb(?:\\s|$)",
    "This drops a table or a database. Ask the user to run it with `! <command>`." ];

.tool_input.command
| split("\\\n") | join(" ")
# 代入の値にある空白や ; は、引用符を外すと区切りに見えるので、値を x に置き換える。閉じの引用符を値の始まりと取り違えないよう、
# ほかの引用も対で読む。値の中のコマンド置換は実行されるので残す
| gsub("(?<name>\\w=)?(?<value>\"(?:[^\"\\\\]|\\\\.)*\"|'[^']*')"; if .name and (.value | test("\\$\\(|`") | not) then .name + "x" else (.name // "") + .value end)
# 引用符を外す前に取り除く。外した後だと、引用符の中の ; や & を区切りと取り違え、その後ろの対象を見落とす
| gsub(temporary_path; "")
| split("\"") | join("") | split("'") | join("")
| first(rules as [$pattern, $reason] | capture(start + "(?<found>" + $pattern + "[^\\s;&|()<>]*)"; "i") | "\($reason) Found: \(.found). If this is only text, write it to a file with the Write tool.")
| {hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: .}}
