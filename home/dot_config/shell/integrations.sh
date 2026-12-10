# shellcheck shell=bash
# bash (~/.bash_profile) と zsh ($ZDOTDIR/.zprofile) が共有するツールのシェル統合 (prompt / hook / completion)。
# env.sh の後に source する。human の zsh は compinit (と aws_completer 用の bashcompinit) を済ませておく。
# _dotfiles_human_shell と _dotfiles_shell は env.sh が設定する。_fnox_hook でも参照するため unset しない
# shellcheck disable=SC2154

# mise activate より前 (starship 等の初期化) では mise だけで入れたツールが PATH に無いため、mise which で実体パスを返す
_tool_path() {
    command -v "$1" 2>/dev/null && return 0
    command -v mise &>/dev/null && mise which "$1" 2>/dev/null
}

if $_dotfiles_human_shell && [ -d "$HOME/.orbstack/shell" ]; then
    # shellcheck source=/dev/null
    source "$HOME/.orbstack/shell/init.$_dotfiles_shell"
elif [ -d "$HOME/.orbstack/bin" ]; then
    export PATH="$PATH:$HOME/.orbstack/bin"
fi

if $_dotfiles_human_shell; then
    if _bin="$(_tool_path starship)"; then
        eval "$("$_bin" init "$_dotfiles_shell")"
    fi

    if _bin="$(_tool_path fzf)"; then
        eval "$("$_bin" "--$_dotfiles_shell")"
    fi

    if _bin="$(_tool_path zoxide)"; then
        eval "$("$_bin" init "$_dotfiles_shell")"
    fi

    if _bin="$(_tool_path direnv)"; then
        eval "$("$_bin" hook "$_dotfiles_shell")"
    fi
fi

if command -v mise &>/dev/null; then
    if $_dotfiles_human_shell; then
        eval "$(mise activate "$_dotfiles_shell")"
    else
        eval "$(mise activate "$_dotfiles_shell" --shims)"
    fi
fi

export OP_ACCOUNT=my.1password.com

if $_dotfiles_human_shell && command -v fnox &>/dev/null; then
    eval "$(fnox activate "$_dotfiles_shell")"
    _fnox_find_1password_config() {
        local dir="$PWD" config
        while [ "$dir" != "/" ]; do
            for config in "$dir"/fnox.toml "$dir"/fnox.local.toml "$dir"/fnox."${FNOX_PROFILE:-default}".toml; do
                [ -f "$config" ] || continue
                if grep -Eq 'type[[:space:]]*=[[:space:]]*["'\'']1password["'\'']' "$config"; then
                    printf '%s\n' "$config"
                    return 0
                fi
            done
            dir="${dir%/*}"
            [ -n "$dir" ] || dir="/"
        done
        return 1
    }

    _fnox_preauth_1password() {
        command -v op &>/dev/null || return 0

        local config_path
        config_path="$(_fnox_find_1password_config)" || return 0

        op whoami >/dev/null 2>&1 && return 0
        [ "${__FNOX_1PASSWORD_PREAUTH_FAILED_FOR:-}" = "$config_path" ] && return 1

        if op signin >/dev/null 2>&1; then
            unset __FNOX_1PASSWORD_PREAUTH_FAILED_FOR
            return 0
        fi
        export __FNOX_1PASSWORD_PREAUTH_FAILED_FOR="$config_path"
        echo "fnox: op signin に失敗したため secret をスキップ中 (op signin 成功後の cd で再読込されます)" >&2
        return 1
    }

    # fnox activate が定義する _fnox_hook を、1Password セッション失効時は hook-env を実行しない版で置き換える。
    # FNOX_PROMPT_AUTH=false は fnox 自身の auth_command 確認プロンプトを抑止するだけで、secret ごとに
    # 並列 spawn される op プロセスの認証ダイアログは素通しになる (secret の数だけダイアログが出る)
    _fnox_hook() {
        local previous_exit_status=$?
        trap -- '' SIGINT
        if _fnox_preauth_1password; then
            eval "$(command fnox hook-env -s "$_dotfiles_shell")"
        fi
        trap - SIGINT
        return $previous_exit_status
    }
fi

# aws_completer は bash 形式の complete -C を前提とする (zsh は bashcompinit 経由)。
# aws-sso の補完は aws-sso-profile 等のヘルパー関数も含むため、completions.sh が生成する
# ファイル名一致の autoload には乗せず、この場で直接 source する
if $_dotfiles_human_shell; then
    if _bin="$(_tool_path aws_completer)"; then
        complete -C "$_bin" aws
    fi
    if _bin="$(_tool_path aws-sso)"; then
        eval "$("$_bin" setup completions --source --shell "$_dotfiles_shell")"
    fi
fi

# Claude Code の github plugin (GitHub MCP server) が読む GITHUB_PERSONAL_ACCESS_TOKEN を gh のトークンから入れる。
# gh のアカウントの切り替えに追従するよう、ファイルにもこのシェルにも残さず、起動のたびに claude のプロセスにだけ渡す
# (gh auth token はシェル起動を遅くしないよう、シェルの初期化ではなくここで呼ぶ。fish は functions/claude.fish)
claude() {
    if [ -z "${GITHUB_PERSONAL_ACCESS_TOKEN:-}" ] && command -v gh &>/dev/null; then
        local gh_token
        gh_token="$(gh auth token 2>/dev/null)"
        if [ -n "$gh_token" ]; then
            GITHUB_PERSONAL_ACCESS_TOKEN="$gh_token" command claude "$@"
            return
        fi
    fi
    command claude "$@"
}

# 個人アカウントで Claude Code / Codex を使う。ログインは CLAUDE_CONFIG_DIR / CODEX_HOME ごとに保存されるので、
# claude / codex と再ログインなしで使い分けられる。設定・skill 等は ~/.claude / ~/.codex への symlink で共有する。
# 両方の変数を渡すのは、session の中から呼ぶもう一方の CLI (claude から codex 等) も個人アカウントで動かすため
# (fish は functions/claude-private.fish・codex-private.fish)
claude-private() {
    CLAUDE_CONFIG_DIR="$HOME/.claude-private" CODEX_HOME="$HOME/.codex-private" claude "$@"
}

codex-private() {
    CLAUDE_CONFIG_DIR="$HOME/.claude-private" CODEX_HOME="$HOME/.codex-private" codex "$@"
}

# Claude Code を Sakana の fugu で使う。--model fugu-cyber のときだけ PAYG の鍵の設定を読む。
# 鍵はプロセスごとに 1 つなので、起動後に /model で fugu-cyber と他のモデルを行き来しても鍵は切り替わらない
# (fish は functions/claude-fugu.fish)
claude-fugu() {
    local settings="$HOME/.claude/settings.fugu.json" model="" prev="" arg
    # プロンプトの文字列に含まれる "--model fugu-cyber" で切り替えないよう、引数の境界で --model の値を見る
    for arg in "$@"; do
        [ "$arg" = -- ] && break
        if [ "$prev" = --model ]; then
            model="$arg"
        elif [ "${arg#--model=}" != "$arg" ]; then
            model="${arg#--model=}"
        fi
        prev="$arg"
    done
    case "$model" in
        fugu-cyber*) settings="$HOME/.claude/settings.fugu-cyber.json" ;;
    esac
    claude --settings "$settings" "$@"
}

unset _bin
