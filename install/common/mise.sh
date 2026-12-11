#!/usr/bin/env bash
set -euo pipefail
declare -F log_step >/dev/null 2>&1 || source "$(dirname "${BASH_SOURCE[0]}")/../lib.sh"

# ツールの導入は、mise の global config が変わるたびに、この prune より先に走る run_onchange_after_90_mise が行う
function prune() {
    log_step "Pruning unused tool versions..."
    # prune は最後に shim を再構築し、どの install にも属さない shim も消す (mise 2026.12.5 で確認) ので reshim は要らない。
    # mise 自体を mise で入れていて prune がその版を消すと shims/mise も消え、bash が hash したそのパスで落ちるので、prune の後に mise を呼ばない
    mise prune --yes
}

function main() {
    require_command mise
    prune
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    main
fi
