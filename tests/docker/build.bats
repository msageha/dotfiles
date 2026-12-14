#!/usr/bin/env bats

# バリアント表 (tag / base image / skip_cli_tools / Dockerfile) は mise.toml の build-<tag> タスクが単一ソース。
# sort と comm の順序と、下の tag の期待値を locale の照合順序 (en_US.UTF-8 は '-' を無視する等) に依らせない
export LC_ALL=C
# 各関数は 1 バリアントを "<tag> <base image> <skip_cli_tools> <Dockerfile>" の 1 行で、tag の順に返す。
mise_variants() {
    sed -nE 's/^run = "mise run docker-build ([^"]+)"$/\1/p' mise.toml | sort
}

# workflow の matrix の variant (`- tag:` で始まる要素) を読む。skip_cli_tools を matrix に持たない workflow は、
# build-args に書いた値を $2 で渡す
workflow_variants() {
    awk -v skip="${2:-}" '
        $1 == "-" && $2 == "tag:" { tag = $3; base = ""; s = skip; next }
        tag != "" && $1 == "base:" { base = $2 }
        tag != "" && $1 == "skip_cli_tools:" { s = $2; gsub(/"/, "", s) }
        tag != "" && $1 == "file:" { print tag, base, s, $2; tag = "" }
    ' "$1" | sort
}

@test "[docker] mise.toml defines every variant task" {
    [ "$(mise_variants | cut -d ' ' -f 1 | tr '\n' ' ')" = "alpine debian debian-min debian-slim-min ubuntu ubuntu-gpu ubuntu-min " ]
}

@test "[docker] CI workflows build the variants as mise.toml defines them" {
    # docker-image-cd.yaml / docker.yaml の matrix は mise.toml の表を写す
    # (fromJSON で動的 matrix にもできるが、build-push-action の with: へ渡す値を静的に読めるよう写しにしている)
    echo "Checking the build matrix of docker-image-cd.yaml"
    diff <(workflow_variants .github/workflows/docker-image-cd.yaml) <(mise_variants)
    local tag
    for tag in $(mise_variants | cut -d ' ' -f 1); do
        echo "Checking ${tag} in the merge job of docker-image-cd.yaml"
        grep -qE "^\s+- ${tag}$" .github/workflows/docker-image-cd.yaml
    done
    # docker.yaml は一部のバリアントを、build-args に書いた 1 つの SKIP_CLI_TOOLS の値でビルドする
    echo "Checking the build matrix of docker.yaml"
    local skip
    skip="$(sed -nE 's/^ +SKIP_CLI_TOOLS=(true|false)$/\1/p' .github/workflows/docker.yaml)"
    [ -n "${skip}" ]
    [ -z "$(comm -23 <(workflow_variants .github/workflows/docker.yaml "${skip}") <(mise_variants))" ]
    for tag in ubuntu-min debian-min alpine; do
        echo "Checking ${tag} in docker.yaml"
        workflow_variants .github/workflows/docker.yaml "${skip}" | grep -q "^${tag} "
    done
}
