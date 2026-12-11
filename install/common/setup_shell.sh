#!/usr/bin/env bash
set -euo pipefail
declare -F log_step >/dev/null 2>&1 || source "$(dirname "${BASH_SOURCE[0]}")/../lib.sh"

function create_bashrc() {
    log_step "Creating .bashrc and source .bash_profile..."
    touch "$HOME/.bashrc"
    if ! grep -Fxq "source \$HOME/.bash_profile" "$HOME/.bashrc"; then
        echo "source \$HOME/.bash_profile" >> "$HOME/.bashrc"
    fi
}

# file から管理ブロックを取り除き、block が空でなければ管理ブロックとして先頭に置く
function replace_zshrc_block() {
    local file="$1" block="$2"
    local block_begin="# >>> dotfiles zsh init >>>"
    local block_end="# <<< dotfiles zsh init <<<"
    [ -n "$block" ] || grep -Fxq "$block_begin" "$file" || return 0
    if grep -Fxq "$block_begin" "$file" && ! grep -Fxq "$block_end" "$file"; then
        log_error "${file} の管理ブロック終了マーカー (${block_end}) が見つかりません。巻き込み削除を避けるため更新をスキップします。手動で修復してください。"
        return 0
    fi
    # symlink はリンクを残してリンク先を置き換える (mv はリンク自体を通常のファイルに置き換える)
    local target mode
    target="$(realpath "$file")"
    # 既存のファイルの権限 (マシン固有の設定を 0600 にしている等) を、置き換えた後のファイルに引き継ぐ (GNU / BSD の stat)
    mode="$(stat -c %a "$target" 2>/dev/null || stat -f %Lp "$target")"
    local tmp
    tmp="$(mktemp "${target}.XXXXXX")"
    {
        if [ -n "$block" ]; then
            printf '%s\n' "$block_begin" "$block" "$block_end"
        fi
        awk -v begin="$block_begin" -v end="$block_end" \
            '$0 == begin {skip=1} !skip {print} $0 == end {skip=0}' \
            "$target"
    } > "$tmp"
    chmod "$mode" "$tmp"
    mv "$tmp" "$target"
}

function create_zshrc() {
    # ~/.zshenv (modify_private_dot_zshenv) が設定する ZDOTDIR の下。chezmoi から実行するこのプロセスには ZDOTDIR が無いのでパスを直接書く
    local zshrc="$HOME/.config/zsh/.zshrc"
    log_step "Creating ${zshrc} and source .zprofile..."
    mkdir -p "$(dirname "$zshrc")"
    # ~/.zshrc のマシン固有の設定 (installer の追記等) を移す。管理ブロックを書き換える直前に移すのは、ZDOTDIR に切り替わる
    # (~/.config/zsh/.zprofile が配置される) までの間、非 login の zsh がどちらの .zshrc も読まない時間を短くするため。
    # 移せないとき (移し先がある・symlink) は、管理ブロックが読むのでその場に残す
    if [ -f "$HOME/.zshrc" ] && [ ! -L "$HOME/.zshrc" ] && [ ! -e "$zshrc" ] && [ ! -L "$zshrc" ]; then
        mv "$HOME/.zshrc" "$zshrc"
    fi
    touch "$zshrc"
    # 管理ブロックはマシン固有の追記 (installer が足すブロック等) より先に実行されるよう先頭に置く
    replace_zshrc_block "$zshrc" "$(
        cat <<'EOF'
# login shell では zsh 自身が $ZDOTDIR/.zprofile を読むため、非 login の対話シェルのみ source する
if [[ ! -o login ]]; then
    source "$ZDOTDIR/.zprofile"
fi
# macOS の /etc/zshrc (.zprofile の後・.zshrc の前に読まれる) が HISTFILE を
# $ZDOTDIR/.zsh_history へ上書きするため、zsh の履歴ファイルは .zshrc 側で設定する。
# SAVEHIST > 0 でないと HISTFILE へ書き込まれない。サイズは bash (.bash_profile) と揃える
HISTFILE="$HOME/.local/state/zsh_history"
HISTSIZE=10000
SAVEHIST=10000
# Terminal.app の /etc/zshrc_Apple_Terminal は、終了時に追記する共有の履歴ファイルを .zshrc より前に
# /etc/zshrc の HISTFILE から決めるので、同じファイルに向け直す
if [[ -n "${SHELL_SESSION_HISTFILE_SHARED-}" ]]; then
    SHELL_SESSION_HISTFILE_SHARED="$HISTFILE"
fi
# 多くの installer は ZDOTDIR を見ずに ~/.zshrc へ書く (ZDOTDIR は export しないので子のプロセスに渡らない)。
# ~/.config/zsh へ移した後に installer が作った ~/.zshrc と、移せずに残した ~/.zshrc を読む
if [[ -r "$HOME/.zshrc" ]]; then
    source "$HOME/.zshrc"
fi
EOF
    )"
    # 移せずに残した ~/.zshrc の管理ブロックは、無くなった ~/.zprofile を読むので取り除く
    if [ -f "$HOME/.zshrc" ]; then
        replace_zshrc_block "$HOME/.zshrc" ""
    fi
}

function main() {
    require_command zsh
    create_bashrc
    create_zshrc
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    main
fi
