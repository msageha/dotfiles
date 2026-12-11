function __fenv_load_fnox
    set -l selected "$argv[1]"
    type -q fnox; or return 0

    path is -f fnox.toml fnox.local.toml fnox.$selected.toml; or return 0
    # fenv の候補には mise だけの環境の名前も入るので、fnox に無い profile なら default を読む
    set -l fnox_profile default
    if test -f fnox.$selected.toml; or contains -- $selected (__fenv_fnox_inline_profiles)
        set fnox_profile $selected
    end
    if not type -q jq
        echo "fenv: jq not found" >&2
        return 1
    end

    # 設定の探索 (親ディレクトリ・fnox.local.toml・fnox.<profile>.toml の merge) は fnox に任せる (-c で設定を渡すと、隣の
    # fnox.local.toml と profile のファイルを読まない)。
    # 1Password の signin と失効時の中断は fnox wrapper (config.fish) が担う。command fnox で迂回すると、失効時に op が secret ごとに認証ダイアログを出す。
    # profile を FNOX_PROFILE で渡すと、wrapper が signin の後に適用する hook-env にも渡り、次の prompt の hook-env がこの shell の
    # profile へ戻すときに、下で入れる値を消すので、-P で渡す。
    # 失敗時の stderr は設定ファイルの抜粋 (secret の値を含みうる) を出すので捨てる
    set -l fnox_json (fnox export -P $fnox_profile -f json 2>/dev/null)
    set -l fnox_status $status
    if test $fnox_status -ne 0
        echo "fenv: failed to load fnox environment (details: fnox check -P $fnox_profile)" >&2
        return $fnox_status
    end

    # env 形式は値によって quote の規則が変わり、複数行の値は行をまたぐので、JSON から key と value を NUL 区切りで取り出す
    set -l pairs (printf '%s\n' $fnox_json | jq -j '.secrets | to_entries[] | .key, "\u0000", .value, "\u0000"' | string split0)
    if test $pipestatus[2] -ne 0
        echo "fenv: failed to parse fnox output" >&2
        return 1
    end
    # 入れた変数と値は、次の fenv が別の環境へ切り替える前に消すために記録する (fenv.fish)
    while set -q pairs[2]
        set -gx $pairs[1] $pairs[2]; or return
        set -ga __fenv_fnox_set $pairs[1] $pairs[2]
        set -e pairs[1..2]
    end
end
