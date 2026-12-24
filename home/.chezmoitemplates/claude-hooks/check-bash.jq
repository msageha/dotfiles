# Bash ツールのコマンドを実行前に検査し、戻せない操作と影響の広い操作を止め (deny)、承認なしで動かせる形 (approved_ssh) でない ssh に
# 承認を求める (ask)。どちらでもなければ何も返さない。文字列だけを見るので、変数の中身や、別のスクリプトの中の操作は見分けられない

# 引用された記号を私用領域の文字 (U+E000 + 元の文字) に置き換える。残る記号は、どれもシェルが解釈する。
# U+E080 + 元の文字は構文の印で、$(…) の中身を囲む () と、heredoc の本文を囲む <> がある。unmask はどれも元の文字に戻す
def mask($symbols): reduce ($symbols | explode[]) as $symbol (.; split([$symbol] | implode) | join([57344 + $symbol] | implode));
def mask: mask(" \t\n;&|()<>\"'`\\#~*?[]!${}");
def unmask: explode | map(if . >= 57344 and . < 57600 then (. - 57344) % 128 else . end) | implode;

# 引用・コメント・heredoc を解き、空白で語に、記号でコマンドに分けられる文字列にする
def lex:
  # {0} の group は、その場では照合せず、\g<…> で呼ぶ定義
  def syntax:
    "(?<expandable>(?>\\$\\g<paren>|\\\\[\\s\\S]|[^\"\\\\$]+|\\$)*){0}"
    + "(?<quoted>\"\\g<expandable>\"|\\$'(?>\\\\[\\s\\S]|[^'\\\\]+)*'|'[^']*'){0}"
    + "(?<heredoc>(?<!<)<<-?[ \\t]*(?<quote>[\"'\\\\]?)(?<tag>[\\w-]+)[\"']?(?<rest>[^\\n]*)\\n(?<body>(?:[^\\n]*\\n)*?)\\t*\\k<tag>(?=[ \\t]*(?:[\\n)]|$))){0}"
    + "(?<comment>(?<![^\\s;&|(])#[^\\n]*){0}"
    + "(?<paren>\\((?>\\g<heredoc>|\\g<quoted>|\\g<paren>|\\g<comment>|\\\\[\\s\\S]|[^()\"'\\\\$<#]+|[$<#])*\\)){0}";
  def substitution: "$\ue0a8" + (if startswith("`") then .[1:-1] else .[2:-1] end | mask) + "\ue0a9";
  # "…" と、引用しない heredoc の中身。変数と $(…) は展開される
  def expand:
    gsub(syntax + "(?<run>\\$\\g<paren>|`[^`]*`)|\\\\(?<escaped>[\"\\\\$`])"; if .run then .run | substitution else .escaped | mask end)
    | mask(" \t\n;&|()<>\"'`\\#~*?[]!");
  gsub(syntax + "\\g<comment>|\\\\(?<escaped>[\\s\\S])|(?<run>[$<>]\\g<paren>|`[^`]*`)|(?<string>\\g<quoted>)|(?<document>\\g<heredoc>)";
    if .escaped then .escaped | mask
    elif .run then .run | substitution
    elif .string then .string | if startswith("\"") then .[1:-1] | expand else ltrimstr("$") | .[1:-1] | mask end
    elif .document then
      # 本文は、読むコマンドの引数として残す。cat <<EOF | bash のように後ろのコマンドへ渡ることもある
      " \ue0bc\(if .quote == "" then .body | expand else .body | mask end)\ue0be " as $body
      | $body + (.rest | lex) + if .rest | contains("|") then $body else "" end
    else "" end);

# 実行されるコマンドを、名前 (ディレクトリを除く) と引数を空白 1 つでつないだ文字列で返す。$(…) と、別のシェルに渡す文字列の中も含む
def commands:
  def script: ltrimstr("\ue0bc") | rtrimstr("\ue0be") | unmask | commands;
  # sudo や timeout の後ろの、option・その値・数値・変数・代入を飛ばした先。option の値かコマンドかを決められない語からは、どちらの読み方も返す
  def launched:
    .[1:] as $words
    | def argument: $words[.] | test("^[-\\d$]|^\\w+=");
      (first(range($words | length) | select((argument or (. > 0 and ($words[. - 1] | startswith("-")))) | not)) // ($words | length - 1)) as $last
      | range($last + 1) | select(argument | not) | $words[.:];
  # 接続先の後ろの引数は、つないだものをリモートのシェルが読む
  def remote:
    "(?: -[46AaCfGgKkMNnqsTtVvXxYy]*(?:[BbcDEeFIiJLlmOoPpQRSWw] ?\\S+)?)*" as $options
    | capture("^ssh" + $options + " [^- ]\\S*" + $options + " (?<script>.+)").script
    | split(" ") | map(if startswith("\ue0bc") then . else unmask end) | join(" ");
  def executed:
    if length == 0 then empty
    elif .[0] | test("^(?:do|then|else|elif|if|while|until|!|\\{|\\w+=.*)$") then .[1:] | executed
    elif .[0] | startswith("\ue0bc") then .[0] | script
    else
      .[0] |= sub("^.*/"; "")
      | .[0] as $name | join(" ") as $line
      | if $line | test("^command -[vV]") then empty
        elif $name | test("^(?:sudo|env|nohup|time|nice|command|builtin|exec|xargs|g?timeout|stdbuf|noglob)$") then launched | executed
        elif $name == "find" then .[range(length) as $i | select(.[$i] | test("^-(?:exec|ok)(?:dir)?$")) | $i + 1:] | .[:index(";" | mask) // length] | executed
        elif $name | test("^(?:bash|zsh|dash|fish|sh)$") then
          # -c の次の引数か、標準入力の heredoc
          (first(range(1; length) as $i | select(.[$i - 1] | test("^-\\w*c$")) | .[$i]) // (.[] | select(startswith("\ue0bc")))) | script
        elif $name == "eval" then .[1:] | join(" ") | script
        else $line, (select($name == "ssh") | $line | remote | commands) end
    end;
  split("\\\n") | join("")
  | lex
  | (scan("\ue0a8([^\ue0a9]*)\ue0a9")[0] | unmask | commands),
    (gsub("\ue0a8[^\ue0a9]*\ue0a9"; "")
     | gsub("(?:(?<![^\\s;&|()])\\d+|&)?(?:<<<|[<>]+&?[ \\t]*[^\\s;&|()<>]+)"; " ")
     | splits("[;&|()\\n]")
     | [split("\t")[] | split(" ")[] | select(. != "")]
     | executed);

# 接続先を変える・手元でコマンドを動かす・手元への経路や鍵を接続先に渡す option (-J・-F・-R・-A・-o ProxyCommand 等) があるので、
# そうでないと分かっている option だけを許す。ドットを含む名前は、mzk- で始まる外部のドメインでありうるので許さない
def approved_ssh:
  def options: "(?: -(?:[46CGNTfnqtv]+|[46CGNTfnqtv]*(?:[Lilp] ?\\S+|o ?(?i:BatchMode|ConnectTimeout|ConnectionAttempts|ExitOnForwardFailure|LogLevel|ServerAliveCountMax|ServerAliveInterval)\\W+\\S+)))*";
  "^ssh" + options + " (?:[\\w.-]+@)?mzk-[\\w-]+" + options + "(?: (?!-)|$)";

# 一時ディレクトリの下の、名前を挙げた対象。消す範囲が文字列から決まらないものは含めない: 一時ディレクトリそのもの (ほかの session と
# 共有する /tmp/claude と /tmp/claude-<uid> も)・変数や波括弧や glob を含むもの・末尾が / のもの (symlink だとリンク先まで消える)
def temporary_path:
  def name: "(?!\\.\\.?(?:[/ ]|$))[^/ {}$*?\\[]+";
  "(?:/private)?(?:/tmp/+(?:claude(?:-\\d+)?/+|(?!claude(?:-\\d+)?(?: |$)))|/var/folders/\\w+/\\w+/T/+)" + name + "(?:/+" + name + ")*(?= |$)";

def denied:
  def git: "^git(?: (?:-[Cc]|--(?:git-dir|work-tree|namespace)) \\S+| -\\S+)* ";
  [ "^rm(?=.* (?:-[a-z]*r[a-z]*|--recursive)(?: |$)).* (?!" + temporary_path + ")(?:/|~|\\$\\{?HOME|\\*|\\{(?:[^ {}]*,)?[/~]|\\.(?:/| |$)|(?:\\S*[/,{])?\\.\\.(?:[/,}]| |$))",
    "Recursive rm is blocked when a target is an absolute path, ~, $HOME, *, . or .. . Paths under a temporary directory are fine when each one is written out (/tmp/<name>; no variable, brace, glob or trailing slash), and so are names inside the current project (build, not ./build). Do not rewrite the command to reach another target; ask the user to run it with `! <command>`." ],
  [ git + "reset(?: .*)? --hard(?: |$)",
    "git reset --hard discards uncommitted changes for good. Use git reset --keep, which stops instead of overwriting them, or ask the user to run it with `! <command>`." ],
  [ git + "push(?: .*)? (?:-[a-z]*f[a-z]*|--force|\\+\\S+)(?: |$)",
    "git push --force can overwrite commits you have not seen. When a force push is allowed, use --force-with-lease=<branch>:<sha>." ],
  [ git + "clean(?: .*)? (?:-[a-z]*f[a-z]*|--force)(?: |$)",
    "git clean -f deletes untracked files, which git cannot restore. Delete the files you created by name, or ask the user to run it with `! <command>`." ],
  [ "^chmod(?: -\\S+)* 0?(?:777|000)(?: |$)",
    "chmod 777 opens the target to every user, and chmod 000 locks its owner out. Change only the bits that are needed." ],
  [ "^killall (?:.* )?(?:finder|dock|systemuiserver|windowserver|loginwindow|kernel_task|launchd|cfprefsd)(?: |$)",
    "This ends a macOS system process. Ask the user to run it with `! <command>`." ],
  [ "^(?:mysql|psql|mariadb|sqlite3|mysqlsh) .*drop\\W+(?:table|database)|^dropdb(?: |$)",
    "This drops a table or a database. Ask the user to run it with `! <command>`." ];

[.tool_input.command | commands] as $commands
| (first($commands[] as $command | denied as [$pattern, $reason] | select($command | test($pattern; "i")) | ["deny", "\($reason) Found: \($command | unmask | .[:200])"])
    // if any($commands[]; startswith("ssh ") and (test(approved_ssh) | not))
       then ["ask", "Only ssh to mzk-* (a name without dots) runs without approval, and only with options known to be harmless."]
       else empty end) as [$decision, $reason]
| {hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: $decision, permissionDecisionReason: $reason}}
