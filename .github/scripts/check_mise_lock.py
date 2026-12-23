"""mise.lock の作り直しが、公開から 7 日の猶予もレビューも経ない配布物を持ち込まないかを検査する。

Renovate の版の更新は minimumReleaseAge で猶予を判定してから自動マージされ、その PR で mise-lock workflow が mise lock を回して
mise.lock を作り直す。作り直しは公開日時を判定しないので、次の 2 つが成り立つときだけ自動マージしてよい。

- mise.toml の版がすべて exact version で、mise.lock の版と一致する。一致すれば mise lock は版を選ばない。
- base にある版の platform と checksum が変わらず、増えも減りもしない。同じ版の配布物の差し替えや追加は、猶予もレビューも経ずに入る。

この 2 つの下では作り直しで取り込めるものが無いので、Renovate の lock file maintenance は使わない。
"""

import argparse
import subprocess
import sys
import tomllib


def _comparable_version(version: str) -> str:
    """mise は mise.toml の版の先頭の v を除いて mise.lock に書く (例: v2.7.2 は 2.7.2) ので、比べる前に除く。"""
    return version.removeprefix("v")


def _requested_versions(mise_toml: dict) -> dict[str, list[str]]:
    versions = {}
    for tool, spec in mise_toml.get("tools", {}).items():
        specs = spec if isinstance(spec, list) else [spec]
        versions[tool] = [_comparable_version(s["version"] if isinstance(s, dict) else s) for s in specs]
    return versions


def _locked_artifacts(mise_lock: dict) -> dict[tuple[str, str], dict[str, str | dict]]:
    """(tool, version) ごとに、platform から配布物を特定する値への対応を返す。

    値は checksum で、checksum の無い platform は取得先 (url 等) で決まるので platform の表全体にする。
    """
    return {
        (tool, entry["version"]): {
            key.removeprefix("platforms."): platform.get("checksum", platform)
            for key, platform in entry.items()
            if key.startswith("platforms.")
        }
        for tool, entries in mise_lock.get("tools", {}).items()
        for entry in entries
    }


def main() -> int:
    parser = argparse.ArgumentParser(description="mise.lock の作り直しを自動マージしてよい状態かを検査する")
    parser.add_argument("--base", default="origin/main", help="配布物を比べる git の ref")
    args = parser.parse_args()

    with open("mise.toml", "rb") as f:
        requested = _requested_versions(tomllib.load(f))
    with open("mise.lock", "rb") as f:
        lock = tomllib.load(f)
    try:
        base_lock = tomllib.loads(
            subprocess.run(
                ["git", "show", f"{args.base}:mise.lock"], check=True, capture_output=True, text=True
            ).stdout
        )
    except subprocess.CalledProcessError as e:
        print(f"cannot read mise.lock at {args.base} (fetch the base branch first): {e.stderr.strip()}", file=sys.stderr)
        return 1

    errors = []
    locked = {tool: sorted(_comparable_version(entry["version"]) for entry in entries) for tool, entries in lock.get("tools", {}).items()}
    for tool in sorted(requested.keys() | locked.keys()):
        if sorted(requested.get(tool, [])) != locked.get(tool, []):
            errors.append(
                f"{tool}: mise.toml requests {requested.get(tool, [])} but mise.lock has {locked.get(tool, [])}"
                " (pin an exact version and run mise lock)"
            )

    # base と同じ版の配布物は、checksum の変更・削除 (mise が検証せずに入れる)・checksum の無い platform の取得先の変更・
    # platform の追加と削除 (猶予もレビューも経ていない) のどれも拒む
    base_artifacts = _locked_artifacts(base_lock)
    for (tool, version), artifacts in sorted(_locked_artifacts(lock).items()):
        base = base_artifacts.get((tool, version))
        if base is not None and base != artifacts:
            changed = sorted(p for p in base.keys() | artifacts.keys() if base.get(p) != artifacts.get(p))
            errors.append(f"{tool}@{version}: artifacts for {', '.join(changed)} differ from {args.base} for the same version")

    for error in errors:
        print(error, file=sys.stderr)
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
