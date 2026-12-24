---
paths:
  - "**/renovate.json"
  - "**/renovate.json5"
  - "**/renovate-preset*"
  - "**/.renovaterc*"
  - "**/.npmrc"
  - "**/pnpm-workspace.yaml"
  - "**/uv.toml"
  - "**/pyproject.toml"
  - "**/mise.toml"
  - "**/.mise.toml"
  - "**/.pre-commit-config.yaml"
---
# Dependency Updates (Renovate and local package managers)

This is the default for configuring an update bot and the package managers' cooldowns, unless the repository's own configuration or a shared preset it extends states another one. A request that only adds a dependency or edits an unrelated part of these files needs just a version public for at least 7 days; do not add a cooldown setting or flag the repository lacks (uv writes even `--exclude-newer` into `uv.lock`, and `--locked` then fails without it). Whether you may merge a given PR follows the AGENTS.md `git` section, not this policy.

- Cooldown: Take only versions that have been public for at least 7 days, both in Renovate (`minimumReleaseAge`) and in the package managers that write lock files or install locally (npm `min-release-age`, pnpm `minimumReleaseAge`, uv `exclude-newer`, mise `minimum_release_age`), because Renovate cannot check what the package manager resolves itself (transitive dependencies, lock file maintenance) or local updates. npm before 11.10 and pnpm before 10.16 ignore their setting, so check the versions the repository and its CI use. mise's setting does not hold back an exact version you write by hand, so check its release date.
- Security fixes: Fixes for known vulnerabilities do not wait, but the package manager's own cooldown still rejects them and the lock file update of the PR fails, so exempt the fixed version there: npm `min-release-age-exclude` (11.17 or later), pnpm `minimumReleaseAgeExclude` with the exact version, uv `exclude-newer-package` with a timestamp just after the fixed version's upload (`false` would also exempt every later version), or Renovate's `toolSettings.minimumReleaseAgeExcludeSecurityUpdates` for the managers it supports. npm takes only a package name, which exempts later versions too, so note beside that entry the date to remove it (7 days after the fixed version's release).
- Automerge: Once CI passes, merge automatically, grouped into few PRs, the minor and patch updates that have passed the cooldown, or that have no release date but come from an official distributor with checksum verification. Leave to a person the major updates and those nothing has screened: security fixes raised without the wait, digest and pin changes (a hijacked tag produces one), and other versions without a release date.
- Gaps: Check each path the cooldown may not reach (lock file maintenance, dependencies that hooks install, tools that CI installs, datasources that report no release date) and state what covers it. By default Renovate holds an update without a release date, lock file maintenance included, as pending for good. Lift that for lock file maintenance (`minimumReleaseAgePackageManagerSync` for npm, pnpm, Yarn and Cargo; `minimumReleaseAge: null` under `lockFileMaintenance` for the others, such as uv and mise) only where the package manager enforces the cooldown. Lift it for any other update without a release date only when it comes from an official distributor with checksum verification.
- Failing updates: First look for the change that adapts the code to the new version. Propose pinning or holding a version only with the reason it cannot be adapted now and the condition for lifting the pin.
- Shared presets: In a repository that extends a preset, change the preset when the rule should hold in every repository, and keep only what is specific to the repository in its own file.
