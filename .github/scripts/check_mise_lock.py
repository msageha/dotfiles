"""mise.lock が、Renovate の lock file maintenance を猶予の判定なしで自動マージしてよい状態かを検査する。

lock file maintenance は公開日時を持たない更新なので、次の 2 つが成り立つときだけ安全に自動マージできる。

- mise.toml の版がすべて exact version で、mise.lock の版と一致する。一致すれば mise lock --bump は版を変えない
  (版を上げる PR は minimumReleaseAge で 7 日の猶予を判定済み)。
- base にある版の checksum が変わらず、増えも消えもしない。同じ版の配布物の差し替えや追加は、猶予もレビューも経ずに入る。
"""

import argparse
import subprocess
import sys
import tomllib


def _requested_versions(mise_toml: dict) -> dict[str, list[str]]:
    versions = {}
    for tool, spec in mise_toml.get("tools", {}).items():
        specs = spec if isinstance(spec, list) else [spec]
        versions[tool] = [s["version"] if isinstance(s, dict) else s for s in specs]
    return versions


def _locked_checksums(mise_lock: dict) -> dict[tuple[str, str, str], str]:
    """(tool, version, platform) から checksum への対応を返す。"""
    checksums = {}
    for tool, entries in mise_lock.get("tools", {}).items():
        for entry in entries:
            for key, platform in entry.items():
                if key.startswith("platforms.") and "checksum" in platform:
                    checksums[(tool, entry["version"], key.removeprefix("platforms."))] = platform["checksum"]
    return checksums


def main() -> int:
    parser = argparse.ArgumentParser(description="mise.lock が lock file maintenance を自動マージしてよい状態かを検査する")
    parser.add_argument("--base", default="origin/main", help="checksum を比べる git の ref")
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
    locked = {tool: sorted(entry["version"] for entry in entries) for tool, entries in lock.get("tools", {}).items()}
    for tool in sorted(requested.keys() | locked.keys()):
        if sorted(requested.get(tool, [])) != locked.get(tool, []):
            errors.append(
                f"{tool}: mise.toml requests {requested.get(tool, [])} but mise.lock has {locked.get(tool, [])}"
                " (pin an exact version and run mise lock)"
            )

    # base と同じ版の配布物は、checksum の変更・削除 (mise が検証せずに入れる)・追加 (猶予もレビューも経ていない) のどれも拒む
    base_checksums = _locked_checksums(base_lock)
    checksums = _locked_checksums(lock)
    base_versions = {(tool, version) for tool, version, _ in base_checksums}
    for key in sorted(base_checksums.keys() | checksums.keys()):
        tool, version, platform = key
        if (tool, version) in base_versions and version in locked.get(tool, []) and base_checksums.get(key) != checksums.get(key):
            errors.append(f"{tool}@{version} ({platform}): checksum differs from {args.base} for the same version")

    for error in errors:
        print(error, file=sys.stderr)
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
