---
name: "gh-fix-ci"
description: "Diagnoses failing GitHub Actions checks on a PR from their logs and, on a fix request, fixes the root cause. Use when the user asks why CI failed (「CI の原因分かる？」), asks to fix failing checks (「CI が failed しているから修正して」「green にして」), or asks to watch CI."
allowed-tools: Bash(gh pr view:*), Bash(gh pr checks:*), Bash(gh run view:*), Bash(gh run list:*), Bash(gh run watch:*), Bash(git status:*), Bash(git diff:*), Bash(git log:*), Read, Grep, Glob
argument-hint: "[optional PR number or URL]"
---

# GitHub Actions CI Fix

Locate failing PR checks, read their GitHub Actions logs and summarize the failures. Whether to also fix, push or watch depends on the request (Step 1).

## Prerequisites

- `gh` CLI authenticated with the `repo` scope (`gh auth status`). The `workflow` scope is needed only to push changes to files under `.github/workflows/`.

## Workflow

### Step 1: Decide the mode

Decide this before touching anything, and stay within it:

- Question (「原因分かる？」「どうして failed している？」): read-only. Report the root cause and fix options; do not change files, branches or runs. When the failing check is on your own work in this session, take the question as Fix instead (AGENTS.md「依頼の解釈」).
- Fix (「failed しているから修正して」): fix the root cause and verify locally, without a plan-approval round. Pause when the fix needs a decision outside the PR's scope (e.g. workflow permissions, dependency version bumps, deleting tests).
- Commit and push are included only when the AGENTS.md `git` section allows them; otherwise stop at a commit-ready state. A request includes them when it says so (「PR に積んで」「green にして」, or 「push して」 together with the fix request), when the failing check follows a push or PR that the same request made and committing is part of that request (pr skill Step 1), or when the fix is a fix-up of a PR that section lets you push without asking.
- Watch (「CI を監視して」): see Step 8.

### Step 2: Resolve the PR

- If the argument (`$ARGUMENTS`; if it is empty or not substituted, the request text) contains a PR number or URL, use that.
- Otherwise, detect the current branch's PR: `gh pr view --json number,url`.

### Step 3: Inspect the checks

```bash
gh pr view <pr> --json mergeable,mergeStateStatus,headRefName,headRefOid,baseRefName
gh pr checks <pr> --json name,state,bucket,link,startedAt,completedAt,workflow
```

- Run `gh pr view` again after `gh pr checks`; if `headRefOid` changed, the checks may belong to another commit, so start this step again. The head SHA recorded here is the one you diagnose.
- `mergeable: CONFLICTING`: `pull_request`-triggered checks do not run while the PR conflicts. In question mode, report the conflict. In fix mode, first choose where to work and confirm `HEAD` as the first item of Step 6 describes, then resolve it with the pr skill's conflict procedure (merge the freshly fetched `origin/<base>` into the PR branch, keep the base's fixes, run lint / test). When Step 1 does not include pushing, merge with `--no-commit` and stop with the resolution staged and verified locally; when it does, commit the merge, push to the destination Step 7 names and continue. If the conflict needs a design decision, present the options and wait.
- Checks still pending: `gh pr checks <pr> --watch` and wait; do not diagnose a partial run.
- For each check in the `fail` or `cancel` bucket, take the run ID from `link` (`.../actions/runs/<run_id>/...`). A cancelled check is not a pass: when a step cancels the whole run after its job fails (a fail-fast pattern), the failing job itself ends as cancelled and `--log-failed` prints nothing, so also look for jobs with a failed step and read their logs. A check cancelled only because a newer run of the same workflow on the PR's current head commit superseded it needs no diagnosis; look at that run instead. When no job has a failed step, read the annotations that `gh run view <run_id>` prints: a job that never got a runner has no steps and no log. Treat the check as unverified only when they do not show the cause either.

  ```bash
  gh run view <run_id> --json name,workflowName,conclusion,status,url,event,headBranch,headSha
  gh run view <run_id> --log-failed
  gh run view <run_id> --json jobs --jq '.jobs[] | select(any(.steps[]; .conclusion == "failure")) | .databaseId'
  gh run view --job <job_id> --log
  ```

### Step 4: Scope non-GitHub Actions checks

If `link` is not a GitHub Actions run (e.g. Buildkite), label it as external and report only its URL; this skill does not debug external CI providers.

### Step 5: Diagnose and summarize the failures

For each failing check, present the check name and run URL, a short log excerpt showing the failure, the cause, and any missing logs. Do not dismiss flaky tests, timeouts and failures that look external as transient: identify the cause and where it comes from (this PR, an earlier commit or PR on the base, the runner, or an external service), using the run's `headSha`, the same job's history on the base (`gh run list --workflow <workflow> --branch <base>`) and the log.

### Step 6: Fix the cause (fix mode)

- Before changing anything, choose where to work as in the AGENTS.md `git` section and confirm that `HEAD` there and the PR's current head (`gh pr view <pr> --json headRefOid`) are both the head SHA whose checks you diagnosed, so the fix and its verification apply to that diagnosis. If the PR has moved, go back to Step 3.
- Fix what actually broke, within the PR's own scope; do not add files or config whose only purpose is to make the check pass.
- Fix the cause when it is in code. When it is outside the code, rerun it once with `gh run rerun <run_id> --failed` when Step 1 includes pushing (a push would start the same jobs) or the user asks for a rerun; otherwise report the cause, its evidence and the proposed rerun, because a rerun also repeats jobs such as deploys and consumes CI resources.
- If an existing test is wrong relative to the intended behavior, fix the test. Add new tests only when the user asks.
- Pin a tool version only when the failure is caused by an upstream change you can cite (release notes / upstream PR) and the code cannot be adapted to it now, and state the condition for lifting the pin; that pin is within the PR's scope, while any other dependency version change is a bump and pauses per Step 1. Do not mix unrelated pins or CI-config changes into the PR.
- Run the failing job's commands locally (or the project's equivalents, e.g. `mise run lint` / `mise run test`) and report the results.

### Step 7: Push and recheck (only when Step 1 includes pushing)

- Commit and push to the destination the pr skill's Step 1 selects (a new PR for a fix to someone else's PR that the user did not ask to push to), then handle the PR title and body as its Steps 1 and 6 say.
- Report what you fixed as soon as that is done, and follow the checks of the PR you pushed to as the pr skill's Step 9 says. On a failed or cancelled check, go back to Step 3.
- Merge only when the AGENTS.md `git` section allows it.

### Step 8: Watch CI or a job on request

When asked to watch CI or a job, keep checking it until it finishes (`gh pr checks <pr> --watch`, `gh run watch <run_id>`, or the job's own status and log commands at a regular interval). Report each failure or anomaly with its cause as soon as you find it, not only the final status.

## Constraints

- Do not push to the base branch unless the user asks for it.
- Do not run the PR's code locally (lint, test, build) when you cannot trust its source, such as an external contributor's fork PR. When a git hook would run it, stop before the git command that fires the hook. Report what was not run.
