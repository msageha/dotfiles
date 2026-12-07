#!/usr/bin/env bash
set -euo pipefail
declare -F log_step >/dev/null 2>&1 || source "$(dirname "${BASH_SOURCE[0]}")/../lib.sh"

# GitHub Actions の ubuntu runner からは antigravity.google が gzip 圧縮した本文を返し、そのまま bash に渡すと
# 構文エラーになるため、--compressed で復号させる
function install_antigravity_cli() {
    log_step "Installing antigravity-cli..."
    # update で呼ぶ agy の有無で判定する (antigravity で判定すると、agy だけ無い環境で agy update が失敗する)
    if ! command -v agy &>/dev/null; then
        curl -fsSL --compressed https://antigravity.google/cli/install.sh | bash
    else
        agy update
    fi
}

function install_claude_code() {
    log_step "Installing Claude Code..."
    if ! command -v claude &>/dev/null; then
        curl -fsSL --compressed https://claude.ai/install.sh | bash
    else
        claude update
    fi
}

function install_codex() {
    log_step "Installing Codex CLI..."
    if ! command -v codex &>/dev/null; then
        # インストーラは /dev/tty があると最後に "Start Codex now?" と聞き、y なら apply の途中で codex を起動するので聞かせない
        curl -fsSL --compressed https://chatgpt.com/codex/install.sh | CODEX_NON_INTERACTIVE=1 sh
    else
        codex update
    fi
}

function main() {
    log_step "=== Installing coding agents ==="
    install_antigravity_cli
    install_claude_code
    install_codex
    log_step "=== All coding agents installed! ==="
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    main
fi
