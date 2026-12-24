# GitLab equivalents

Read this when the remote is on GitLab. The steps of the pr and improve-pr skills stay the same; replace their GitHub commands with these (`<mr>` is the MR number or its source branch).

| Operation | GitLab |
|---|---|
| Default branch | `glab repo view -F json --jq .default_branch` |
| MR for a branch | `glab mr list --source-branch <branch> --all -F json` (`iid`, `state`, `sha`; without `--all`, a merged one does not show) |
| The user's own login | `glab api user` (`username`) |
| MR title, body, author, target branch, base and head SHA and merge state | `glab mr view <mr> -F json` (`author.username`, `target_branch`, `diff_refs.base_sha`, `sha`, `detailed_merge_status`, and its latest pipeline) |
| Fetch the head | `git fetch origin <base> merge-requests/<number>/head` |
| Check out the MR | `glab mr checkout <mr>`; when another worktree uses its branch, add `--branch <unused-name>` |
| Open an MR | `glab mr create --source-branch <branch> --target-branch <base> --title "<title>" --description-file <body-file> --yes` |
| Update the title and body | `glab mr update <mr> --title "<title>" --description-file <body-file>` |
| Change the target branch | `glab mr update <mr> --target-branch <base>` |
| Merge | `glab mr merge <mr> --sha <sha>`; while a pipeline is running it sets auto-merge, so add `--auto-merge=false` when the user says not to wait for CI and the project does not require the pipeline to succeed |
| Watch CI | `glab ci status --live --branch <branch>` |

- A merged results pipeline tests a merge commit, so its SHA differs from the MR's `sha`.
- Use `--squash-before-merge` (on `glab mr create` and `update`) and `--remove-source-branch` only when the user requests them. On `glab mr merge`, the option for a squash merge is `--squash`.
- Description templates are in `.gitlab/merge_request_templates/`.
- For a GitHub command without a row here (review threads, a failed job's log, a search of open MRs), look for the equivalent in `glab <command> --help` or `glab api`; when there is none, report that step as not done.
- These skills do not define an API route for reading an MR that cannot be fetched: report that and stop.
