#!/usr/bin/env bash
set -euo pipefail
declare -F log_step >/dev/null 2>&1 || source "$(dirname "${BASH_SOURCE[0]}")/../lib.sh"

function create_directories() {
    log_step "Creating directories..."
    mkdir -p "$HOME/.local/bin"   # ローカルコマンド (git-open / GOBIN / uv / mise 等) の配置先
    mkdir -p "$HOME/.local/state" # シェル / REPL 履歴 (HISTFILE 等) の保存先
    mkdir -p "$HOME/.cache/zsh"   # zsh 補完キャッシュ (zcompdump) の保存先
}

# XDG の場所を使うよう設定したツール (env.sh・fish の config.fish・go env・~/.zshenv の ZDOTDIR) は元の場所を読まないので、
# 既存のデータを移す。移し先にもデータがあると機械的には統合できないので、元の場所を残して知らせる
function move_to_xdg() {
    local from="$1" to="$2"
    [ -e "$from" ] || [ -L "$from" ] || return 0
    if [ -e "$to" ] || [ -L "$to" ]; then
        log_warn "${from} と ${to} の両方があります。${from} は読まれないので、必要なデータを ${to} へ移してから削除してください。"
        return 0
    fi
    # symlink は移すと相対パスのリンク先が変わる
    if [ -L "$from" ]; then
        log_warn "${from} は symlink なので移しません。${to} から参照できるようにしてください。"
        return 0
    fi
    mkdir -p "$(dirname "$to")"
    mv "$from" "$to"
}

function move_data_to_xdg() {
    log_step "Moving data to XDG base directories..."
    move_to_xdg "$HOME/.ipython" "$HOME/.config/ipython"
    move_to_xdg "$HOME/.jupyter" "$HOME/.config/jupyter"
    move_to_xdg "$HOME/Works/pkg/mod" "$HOME/.cache/go/mod"
    move_to_xdg "$HOME/.zlogin" "$HOME/.config/zsh/.zlogin"
    move_to_xdg "$HOME/.zlogout" "$HOME/.config/zsh/.zlogout"

    [[ "$(uname)" == "Darwin" ]] || return 0
    move_to_xdg "$HOME/.matplotlib" "$HOME/.config/matplotlib"
    # Terminal.app は保存したセッションを ${ZDOTDIR:-$HOME}/.zsh_sessions から復元し、起動中のセッションは終了時に
    # 起動時のディレクトリへ書き込むので、Terminal.app の実行中は移さない
    if pgrep -xq Terminal && { [ -e "$HOME/.zsh_sessions" ] || [ -L "$HOME/.zsh_sessions" ]; }; then
        log_warn "Terminal.app の実行中は ${HOME}/.zsh_sessions を移しません。Terminal.app を終了してから ${HOME}/.config/zsh/.zsh_sessions へ移してください。"
    else
        move_to_xdg "$HOME/.zsh_sessions" "$HOME/.config/zsh/.zsh_sessions"
    fi
    # Terminal.app が共有の履歴として書いていたファイル。shell の履歴と形式が同じとは限らないので統合しない
    if [ -f "$HOME/.zsh_history" ]; then
        log_warn "${HOME}/.zsh_history は読まれません。要る履歴は ${HOME}/.local/state/zsh_history へ移してから削除してください。"
    fi
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    create_directories
    move_data_to_xdg
fi
