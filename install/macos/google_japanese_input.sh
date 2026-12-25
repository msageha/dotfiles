#!/usr/bin/env bash
set -euo pipefail
declare -F log_step >/dev/null 2>&1 || source "$(dirname "${BASH_SOURCE[0]}")/../lib.sh"

function open_input_source_settings() {
    if [[ "$(defaults read com.apple.inputsources AppleEnabledThirdPartyInputSources 2>/dev/null)" == *com.google.inputmethod.Japanese* ]]; then
        log_step "Google 日本語入力は既に入力ソースにあります。スキップします。"
        return 0
    fi

    # Apple 以外の入力ソースの登録先 (com.apple.inputsources) は、macOS のシステムポリシーが書き込みを拒否する。
    # 有効化の API (TISEnableInputSource) も成功を返すだけで登録しないことがあるため、設定画面を開いてユーザーに選ばせる
    log_step "キーボードの設定を開きます。「入力ソース」の「編集」で Google の「ひらがな」を追加し、macOS 標準の日本語入力を削除してください。"
    open "x-apple.systempreferences:com.apple.Keyboard-Settings.extension" || \
        log_warn "キーボードの設定を開けませんでした。システム設定 > キーボード を開いてください。"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    open_input_source_settings
fi
