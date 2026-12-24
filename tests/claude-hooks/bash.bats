#!/usr/bin/env bats

# ~/.claude/settings.json の、Bash のコマンドを検査する PreToolUse hook の判定を確かめる。
# コマンドは文字列として hook に渡すだけで、実行しない。

bats_require_minimum_version 1.5.0

function setup_file() {
    # ユーザーの config には API キーが入りうるので、空の config で描画する
    local config="${BATS_FILE_TMPDIR}/chezmoi.toml"
    : > "${config}"
    chezmoi --config "${config}" --source "${PWD}" execute-template \
        < home/dot_claude/modify_private_settings.json > "${BATS_FILE_TMPDIR}/settings.json"

    local count i
    count="$(bash_hooks 'length')"
    [ "${count}" -gt 0 ]
    for ((i = 0; i < count; i++)); do
        bash_hooks ".[${i}].command" > "${BATS_FILE_TMPDIR}/hook-${i}.sh"
    done
}

function bash_hooks() {
    jq -r "[.hooks.PreToolUse[] | select(.matcher == \"Bash\") | .hooks[]] | $1" "${BATS_FILE_TMPDIR}/settings.json"
}

# Claude Code と同じ入力を全ての hook に渡し、返った JSON を並べる。hook が失敗したら失敗する
function run_hooks() {
    local input hook
    input="$(jq -nc --arg command "$1" '{tool_name: "Bash", tool_input: {command: $command}}')"
    for hook in "${BATS_FILE_TMPDIR}"/hook-*.sh; do
        sh "${hook}" <<< "${input}" || return 1
    done
}

# deny: 止める。ask: 承認を求める。none: hook は口を出さず、通常の permission の判定に任せる
function assert_decision() {
    local expected="$1" output actual
    output="$(run_hooks "$2")"
    actual="$(jq -rs 'map(.hookSpecificOutput.permissionDecision) | unique | join(" ") | if . == "" then "none" else . end' <<< "${output}")"
    if [ "${actual}" != "${expected}" ]; then
        echo "expected: ${expected}, actual: ${actual}"
        return 1
    fi
}

@test "[claude-hooks] bash - recursive rm outside the project is denied" {
    assert_decision deny 'rm -rf /'
    assert_decision deny 'rm -rf /usr/local/lib'
    assert_decision deny 'rm -rf ~/work'
    assert_decision deny 'rm -rf "$HOME/work"'
    assert_decision deny 'rm -rf ${HOME}/work'
    assert_decision deny 'rm -rf ../other'
    assert_decision deny 'rm -rf .'
    assert_decision deny 'rm -rf ./build'
    assert_decision deny 'rm -rf *'

    assert_decision deny 'rm -r ~/work'
    assert_decision deny 'rm -f -R ~/work'
    assert_decision deny 'rm --force --recursive ~/work'
    assert_decision deny 'rm -rf -- ~/work'
}

@test "[claude-hooks] bash - recursive rm is denied when any of its targets is outside the project" {
    assert_decision deny 'rm -rf build ~/work'
    assert_decision deny 'rm -rf /tmp/work ~/work'
    assert_decision deny 'rm -rf "/tmp/work" "/usr/local/lib"'
}

@test "[claude-hooks] bash - rm of project names and of single files is left to the permission rules" {
    assert_decision none 'rm -rf build dist/assets'
    assert_decision none 'rm -rf build > /dev/null'
    assert_decision none 'find . -name cache -exec rm -rf {} \; -o -path /usr/local'
    assert_decision none 'rm -rf "$TMPDIR/work"'
    assert_decision none 'rm ~/notes.txt'
    assert_decision none 'rm -f /usr/local/bin/tool'
}

@test "[claude-hooks] bash - recursive rm of named paths under a temporary directory is left to the permission rules" {
    assert_decision none 'rm -rf /tmp/work'
    assert_decision none 'rm -rf /private/tmp/work/cache'
    assert_decision none 'rm -rf /tmp/claude-501/work'
    assert_decision none 'rm -rf /var/folders/ab/cd12/T/work'
    assert_decision none 'rm -rf "/tmp/work" /tmp/other && echo done'
    assert_decision none 'rm -rf "/tmp/my work"'
}

@test "[claude-hooks] bash - recursive rm is denied when the text does not settle what it removes under a temporary directory" {
    assert_decision deny 'rm -rf /tmp/*'
    assert_decision deny 'rm -rf /tmp/work-?'
    assert_decision deny 'rm -rf /tmp/$name'
    assert_decision deny 'rm -rf "/tmp/${name}"'
    assert_decision deny 'rm -rf /tmp/{work,other}'
    assert_decision deny 'rm -rf /tmp/work/../../etc'
    # 末尾の / は、symlink のリンク先まで消す
    assert_decision deny 'rm -rf /tmp/work/'
}

@test "[claude-hooks] bash - recursive rm of a temporary directory shared with other sessions is denied" {
    assert_decision deny 'rm -rf /tmp'
    assert_decision deny 'rm -rf /tmp/'
    assert_decision deny 'rm -rf /tmp/claude'
    assert_decision deny 'rm -rf /private/tmp/claude-501'
}

@test "[claude-hooks] bash - git reset --hard is denied and other resets are not" {
    assert_decision deny 'git reset --hard'
    assert_decision deny 'git reset -q --hard HEAD~1'
    assert_decision deny 'git -C ../repo reset --hard origin/main'
    assert_decision deny 'git -c core.pager=cat reset --hard'

    assert_decision none 'git reset --keep HEAD~1'
    assert_decision none 'git reset --soft HEAD~1'
}

@test "[claude-hooks] bash - git push that forces without a lease is denied" {
    assert_decision deny 'git push --force'
    assert_decision deny 'git push origin topic --force'
    assert_decision deny 'git push -f origin topic'
    assert_decision deny 'git push -uf origin topic'
    assert_decision deny 'git push origin +topic'
    assert_decision deny 'git -C ../repo push --force'
}

@test "[claude-hooks] bash - git push without force, or with a lease, is left to the permission rules" {
    assert_decision none 'git push -u origin topic'
    assert_decision none 'git push --force-with-lease=topic:0123abc origin topic'
    # 後ろに続くコマンドの -F・-f は push の option ではない
    assert_decision none 'git push && gh pr create -F body.md'
    assert_decision none 'git push origin topic; tail -f push.log'
}

@test "[claude-hooks] bash - git clean is denied only when it deletes" {
    assert_decision deny 'git clean -f'
    assert_decision deny 'git clean -xdf'
    assert_decision deny 'git clean -d --force'
    assert_decision deny 'git -C ../repo clean -fd'

    assert_decision none 'git clean -n'
}

@test "[claude-hooks] bash - chmod 777 and 000 are denied and other modes are not" {
    assert_decision deny 'chmod 777 script.sh'
    assert_decision deny 'chmod -R 0777 build'
    assert_decision deny 'chmod 000 script.sh'

    assert_decision none 'chmod 755 script.sh'
    assert_decision none 'chmod +x script.sh'
}

@test "[claude-hooks] bash - killall is denied only for macOS system processes" {
    assert_decision deny 'killall Finder'
    assert_decision deny 'killall Safari cfprefsd'

    assert_decision none 'killall node'
}

@test "[claude-hooks] bash - dropping a table or a database is denied and other statements are not" {
    assert_decision deny 'psql -d app -c "DROP TABLE users"'
    assert_decision deny 'sqlite3 app.db "drop table users"'
    assert_decision deny 'mysql -e "DROP DATABASE app"'
    assert_decision deny 'dropdb app'
    assert_decision deny $'psql app <<\'SQL\'\nDROP TABLE users;\nSQL'

    assert_decision none 'psql -d app -c "SELECT count(*) FROM users"'
}

@test "[claude-hooks] bash - a denied operation is found wherever the shell starts a command" {
    assert_decision deny 'cd ../repo && rm -rf ~/work'
    assert_decision deny 'true; rm -rf ~/work'
    assert_decision deny 'false || rm -rf ~/work'
    assert_decision deny $'cd ../repo\nrm -rf ~/work'
    assert_decision deny $'git \\\n  push --force'
    assert_decision deny 'echo "$(rm -rf ~/work)"'
    assert_decision deny $'cat <<EOF\n$(rm -rf ~/work)\nEOF'
    assert_decision deny 'for d in a b; do rm -rf ~/$d; done'
    assert_decision deny 'if true; then rm -rf ~/work; fi'
    assert_decision deny '{ rm -rf ~/work; }'
    assert_decision deny 'FORCE=1 rm -rf ~/work'
    assert_decision deny 'sudo -u root rm -rf /usr/local/lib'
    assert_decision deny 'ls | xargs rm -rf ~/work'
    assert_decision deny '/bin/rm -rf ~/work'
    assert_decision deny '\rm -rf ~/work'
    assert_decision deny 'timeout "$limit" rm -rf ~/work'
    assert_decision deny 'find . -name cache -exec rm -rf ~/work \;'
    assert_decision deny '>/dev/null git reset --hard'
}

@test "[claude-hooks] bash - a denied operation is found in the text handed to another shell" {
    assert_decision deny "bash -c 'cd ../repo && rm -rf ~/work'"
    assert_decision deny 'zsh -lc "git reset --hard"'
    assert_decision deny 'eval "rm -rf ~/work"'
    assert_decision deny $'bash <<\'EOF\'\nrm -rf ~/work\nEOF'
    assert_decision deny $'ssh mzk-nas <<\'EOF\'\nrm -rf /srv/app\nEOF'
    assert_decision deny "ssh mzk-nas 'cd /srv && sudo rm -rf /srv/app'"
    # 引用符を入れ子にするために、隣り合う引用で 1 つの引数を組む書き方
    assert_decision deny "bash -c 'echo '\"'\"'a b'\"'\"'; rm -rf ~/work'"

    assert_decision deny $'cat <<\'EOF\' | ssh mzk-nas bash\nrm -rf /srv/app\nEOF'

    assert_decision none "ssh mzk-nas 'cd /srv/app && rm -rf cache'"
    assert_decision none $'ssh mzk-nas \'cat > clean.sh\' <<\'EOF\'\nrm -rf /srv/app\nEOF'
}

@test "[claude-hooks] bash - quotes before a denied operation do not hide it" {
    assert_decision deny 'message="a; b" git reset --hard'
    # 1 つ目の引数の閉じの引用符から 2 つ目の引数の開きの引用符までを、key= の値と読み違えると見落とす
    assert_decision deny 'echo "key="; git reset --hard; printf " done"'
    assert_decision deny 'git -C "../my repo" reset --hard'
    assert_decision deny 'git push origin "$(git branch --show-current)" --force'
    assert_decision deny $'ls # it\'s here\nrm -rf ~/work'
    assert_decision deny $'echo "$(ls # it\'s here\nrm -rf ~/work)"'
    assert_decision deny $'git commit -m "$(cat <<\'EOF\'\nfix: it\'s broken\nEOF\n)" && git push --force'
}

@test "[claude-hooks] bash - text that only mentions a denied operation is left to the permission rules" {
    assert_decision none "grep -rn 'git reset --hard' docs"
    assert_decision none 'rg "rm -rf ~/work" docs'
    assert_decision none 'bash notify.sh "git reset --hard"'
    assert_decision none 'git commit -m "fix: cd と && rm -rf ~/work を直す"'
    assert_decision none $'cat > notes.md <<\'EOF\'\nrm -rf ~/work\nEOF'
    assert_decision none $'git commit -m "$(cat <<\'EOF\'\nfix: it\'s "cd; git push --force origin topic"\nEOF\n)"'
    assert_decision none 'ls # 前の手順; rm -rf ~/work'
}

@test "[claude-hooks] bash - a denial tells the agent which part of the command was stopped" {
    local reason
    reason="$(run_hooks 'cd ../repo && rm -rf "$HOME/my work" && echo done' | jq -r '.hookSpecificOutput.permissionDecisionReason')"
    echo "${reason}"
    [[ "${reason}" == *'rm -rf $HOME/my work' ]]
}

@test "[claude-hooks] bash - ssh to mzk-* runs without asking" {
    assert_decision none 'ssh mzk-nas'
    assert_decision none 'ssh admin@mzk-nas uptime'
    assert_decision none "ssh mzk-nas 'cd /srv/app && docker compose ps'"
    assert_decision none 'ssh -p 2222 -l admin mzk-nas uptime'
    assert_decision none 'ssh -o BatchMode=yes -o ConnectTimeout=5 mzk-nas uptime'
    assert_decision none 'ssh mzk-nas uptime && ssh mzk-pi uptime'
}

@test "[claude-hooks] bash - ssh to any other host asks for approval" {
    assert_decision ask 'ssh example.com'
    assert_decision ask 'ssh admin@192.0.2.1 uptime'
    # ドットを含む名前は、外部のドメインでありうる
    assert_decision ask 'ssh mzk-nas.example.com uptime'
    assert_decision ask 'ssh "$host" uptime'
    assert_decision ask 'ssh mzk-nas uptime; ssh example.com uptime'
}

@test "[claude-hooks] bash - ssh to mzk-* asks when an option can change the route or expose local resources" {
    assert_decision ask 'ssh -J example.com mzk-nas uptime'
    assert_decision ask 'ssh mzk-nas -J example.com uptime'
    assert_decision ask 'ssh -A mzk-nas uptime'
    assert_decision ask 'ssh -F other_config mzk-nas uptime'
    assert_decision ask 'ssh -R 8080:localhost:80 mzk-nas'
    assert_decision ask 'ssh -o ProxyCommand="nc example.com 22" mzk-nas uptime'
    assert_decision ask 'ssh -o StrictHostKeyChecking=no mzk-nas uptime'
}

@test "[claude-hooks] bash - ssh to another host is found wherever the shell starts a command" {
    assert_decision ask 'cd ../repo && ssh example.com uptime'
    assert_decision ask $'cd ../repo\nssh example.com uptime'
    assert_decision ask 'cat script.sh | ssh example.com sh'
    assert_decision ask 'cat script.sh|ssh example.com sh'
    assert_decision ask 'result="$(ssh example.com uptime)"'
    assert_decision ask 'for h in a b; do ssh $h uptime; done'
    assert_decision ask 'timeout 5 ssh example.com uptime'
    assert_decision ask 'LC_ALL=C ssh example.com uptime'
    assert_decision ask '/usr/bin/ssh example.com uptime'
    assert_decision ask "bash -c 'ssh example.com uptime'"
}

@test "[claude-hooks] bash - commands that only mention ssh are left to the permission rules" {
    assert_decision none "grep -E 'scp|ssh foo' access.log"
    assert_decision none 'ssh-keygen -l -f key.pub'
    assert_decision none 'command -v ssh rsync'
    assert_decision none "printf '%s\n' ssh example.com"
    assert_decision none "git commit -m 'docs: ssh の手順を直す'"
}

@test "[claude-hooks] bash - a command is blocked when its check cannot run" {
    # Claude Code は、onFailure が block の hook が失敗するとコマンドを止める
    [ "$(bash_hooks 'all(.onFailure == "block")')" = "true" ]
    local hook
    for hook in "${BATS_FILE_TMPDIR}"/hook-*.sh; do
        # jq が見つからない PATH で動かす
        PATH="${BATS_TEST_TMPDIR}" run ! /bin/sh "${hook}" <<< '{"tool_name": "Bash", "tool_input": {"command": "ls"}}'
    done
}
