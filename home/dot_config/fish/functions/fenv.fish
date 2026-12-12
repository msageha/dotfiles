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

    # 前の fenv が入れたままの fnox の secret は、切り替え先の mise / fnox のプロセスにも渡さないよう、取得の前に消す。
    # fnox の hook (config.fish) が入れ直した値は残し、上書きされる前の値は別のプロジェクトの secret でありうるので戻さない
    set -l stale
    while set -q __fenv_fnox_set[2]
        if test "$$__fenv_fnox_set[1]" = "$__fenv_fnox_set[2]"
            set -a stale $__fenv_fnox_set[1..2]
            set -eg $__fenv_fnox_set[1]
        end
        set -e __fenv_fnox_set[1..2]
    end

    set -l failed false
    set -l mise_env
    if type -q mise; and path is -f mise.toml mise.local.toml mise.$selected.toml mise.$selected.local.toml
        set -l mise_env_args
        test "$selected" = default; or set mise_env_args -E $selected
        set mise_env (mise $mise_env_args env -s fish | string collect)
        if test $pipestatus[1] -ne 0
            echo "fenv: failed to load mise environment" >&2
            set failed true
        end
    end
    set -l pairs
    if test $failed = false
        set pairs (__fenv_fnox_export "$selected" | string split0)
        test $pipestatus[1] -eq 0; or set failed true
    end
    # 取得に失敗したときは、今の環境を保つよう消した値を戻す
    if test $failed = true
        set -g __fenv_fnox_set $stale
        while set -q stale[2]
            set -gx $stale[1] $stale[2]
            set -e stale[1..2]
        end
        return 1
    end

    printf '%s' $mise_env | source
    while set -q pairs[2]
        set -gx $pairs[1] $pairs[2]; or return
        set -ga __fenv_fnox_set $pairs[1] $pairs[2]
        set -e pairs[1..2]
    end
end
