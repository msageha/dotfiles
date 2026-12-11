function fenv -d "カレントディレクトリの mise / fnox の環境を選んで読み込む"
    if not type -q fzf
        echo "fenv: fzf not found" >&2
        return 1
    end

    # mise.<env>.toml・mise.<env>.local.toml は環境 <env> の、fnox.<profile>.toml は profile <profile> の設定。
    # mise.local.toml と fnox.local.toml は環境によらず読まれるので、候補にしない
    set -l candidates default
    for env_file in mise.*.toml
        test -f "$env_file"; and set -a candidates (string replace -r '^mise\.(.+?)(\.local)?\.toml$' '$1' -- "$env_file" | string match -v local)
    end
    for env_file in fnox.*.toml
        test -f "$env_file"; and set -a candidates (string replace -r '^fnox\.(.+)\.toml$' '$1' -- "$env_file" | string match -v local)
    end
    # fnox の設定の [profiles.<profile>] で定義した profile はファイルを持たないので、fnox から名前を取る
    set -a candidates (__fenv_fnox_inline_profiles)

    set -l selected (printf '%s\n' $candidates | sort -u | fzf --select-1 --prompt='env> ')
    if test -z "$selected"
        return 1
    end

    # 前に選んだ環境の fnox にだけある secret を、切り替えた後のコマンドに渡さないよう、mise と fnox を読み込む前に消す。
    # 消すのは fenv が入れたままの値だけで、その後に fnox の hook が入れ直した値は残す。fenv が上書きする前の値は、
    # どのディレクトリのものか分からず、戻すと別のプロジェクトの secret を残しうるので戻さない
    while set -q __fenv_fnox_set[2]
        test "$$__fenv_fnox_set[1]" = "$__fenv_fnox_set[2]"; and set -eg $__fenv_fnox_set[1]
        set -e __fenv_fnox_set[1..2]
    end

    if type -q mise; and path is -f mise.toml mise.local.toml mise.$selected.toml mise.$selected.local.toml
        set -l mise_env_args
        test "$selected" = default; or set mise_env_args -E $selected
        mise $mise_env_args env -s fish | source
        if test $pipestatus[1] -ne 0
            echo "fenv: failed to load mise environment" >&2
            return 1
        end
    end

    __fenv_load_fnox "$selected"
end
