#!/usr/bin/env fish

function main
    if not type -q fisher
        echo (set_color blue)"Installing Fisher..."(set_color normal)
        # fish_plugins に fisher 自身も載っているので、関数を読み込めば次の fisher update が fisher ごと入れる。
        # fisher install も fish_plugins の全プラグインを取得するため、併用すると取得が 2 回になる
        curl -fsL https://raw.githubusercontent.com/jorgebucaran/fisher/main/functions/fisher.fish | source
    end

    echo (set_color blue)"Updating Fisher plugins..."(set_color normal)
    fisher update
    set -l update_status $status

    fish_update_completions

    return $update_status
end

if not status --is-interactive
    main
end
