# codex-gate

A GitHub Action that sets the commit status `codex` on a pull request's latest commit: `pending` until
[Codex](https://chatgpt.com/codex) has finished reviewing exactly that commit, then `success`. Require the status in a
ruleset and a pull request can't merge before Codex has reviewed what will merge.

Codex keeps a summary comment on each pull request it reviews, with its state in a hidden marker:
`<!-- codex-review-state:v1 {"code_review": {"commit_sha": …, "status": …}} -->`. The action reads the latest summary
written by `chatgpt-codex-connector[bot]` and sets:

| The pull request | `codex` |
| --- | --- |
| Codex's latest summary says `completed` for the head commit | `success` |
| no summary yet, a review running, or a review of an earlier commit | `pending` |
| the latest summary carries no `codex-review-state:v1` marker it can parse | `error`, naming the comment: Codex changed its format, and this action needs an update |
| every commit made by one of `trusted-apps` and signed by GitHub (and, with `trusted-paths`, changing only those paths) | `success`, without Codex |
| a draft opened by `merge-queue-app` from a branch under `merge-queue-prefix` | `success`, without Codex |

Findings Codex leaves don't hold the status: require resolved review threads in the same ruleset for that.

## Usage

```yaml
# .github/workflows/codex.yml
name: codex
on:
  pull_request_target:
    types: [opened, synchronize, reopened, ready_for_review]
  issue_comment:
    types: [created, edited]
permissions:
  pull-requests: read
  issues: read
  statuses: write
concurrency:
  group: codex-${{ github.event.pull_request.number || github.event.issue.number }}
  cancel-in-progress: false
jobs:
  status:
    if: >-
      github.event_name == 'pull_request_target' ||
      (github.event.issue.pull_request && github.event.comment.user.login == 'chatgpt-codex-connector[bot]')
    runs-on: ubuntu-latest
    timeout-minutes: 5
    steps:
      - uses: fakta-ai/codex-gate@v1.1.0
```

Then require the status check `codex` (from GitHub Actions) on the default branch. `pull_request_target` and
`issue_comment` run the default branch's workflow, and the job checks out nothing, so a pull request can't change the
gate that judges it. Codex edits its summary as it works, and each edit runs the job again.

The runner needs `bash`, `jq` and `gh`, as GitHub's hosted runners have.

## Inputs

| Input | Default | What it does |
| --- | --- | --- |
| `repository` | the workflow's repository | the pull request's repository, `owner/name` |
| `pull-request` | the event's pull request | its number |
| `token` | `github.token` | needs `pull-requests: read`, `issues: read` and `statuses: write` |
| `trusted-apps` | none | GitHub App bot accounts, one `<login> <id>` per line, whose pull requests pass without Codex when every commit is theirs and signed by GitHub |
| `trusted-paths` | none | when set, a trusted App's pull request passes only when every file it changes (a rename's old path too) matches one of these paths, one per line; `*` matches within one path segment, `**` across segments ([Trusted paths](#trusted-paths)) |
| `merge-queue-app` | none | a merge queue App's bot account, `<login> <id>`, whose draft pull requests pass without Codex |
| `merge-queue-prefix` | none | the branch prefix of the queue's drafts; set with `merge-queue-app` |
| `dry-run` | `false` | `true` decides and prints the status without setting it |

The action prints the status as one line of JSON, `{"sha", "state", "context", "description"}`, and has no outputs.

### Trusted Apps

Codex reviews pull requests people open, not those an App opens, so an update bot's pull request would wait for ever.
List the bot's account with its id (`gh api users/<login>` shows it), for example:

```yaml
      - uses: fakta-ai/codex-gate@v1.1.0
        with:
          trusted-apps: |
            dependabot[bot] 49699333
            renovate[bot] 29139614
          trusted-paths: flake.lock
```

A commit counts as the App's only when GitHub links its author to that account, by id and login, and GitHub signed it
(committer `web-flow`, signature valid): GitHub signs a commit made through its API only when the request names no
other author or committer, so someone using the App's address can't make one. One commit by anyone else, a merge of
the default branch included, makes the pull request wait for Codex. The commits judged are the head's: a pull request
with more than 250 commits, GitHub's listing limit, waits for Codex.

### Trusted paths

Each line of `trusted-paths` is a path relative to the repository's root, matched against the whole of each changed
file's path:

| pattern | matches | doesn't match |
| --- | --- | --- |
| `flake.lock` | `flake.lock` | `sub/flake.lock` |
| `packages/*/package.json` | `packages/web/package.json` | `packages/web/sub/package.json` |
| `**/CHANGELOG.md` | `CHANGELOG.md`, `a/b/CHANGELOG.md` | `a/OLD-CHANGELOG.md` |
| `docs/**` | `docs/a.md`, `docs/x/y.md` | `docs.md` |

`*` matches any characters but `/`, `**` any characters, and `**/` any number of leading folders, none included.
Every other character, `.` and `?` among them, matches only itself. The list applies to every trusted App, so to hold
two Apps to different files, run the action twice, choosing the step by the pull request's author.

### Merge queues

A merge queue that opens a draft pull request to test the default branch with queued pull requests merged in (such as
Mergify's) would wait for a review nobody gives. With `merge-queue-app` and `merge-queue-prefix` set, such a draft
passes: opened by that App, still a draft, from a branch of the same repository under the prefix. Its queued pull
requests each passed this gate before they were queued. Marked ready for review, it waits for Codex as any other.

```yaml
          merge-queue-app: mergify[bot] 37929162
          merge-queue-prefix: mergify/merge-queue/
```

## Failures

A failed GitHub API call fails the job without setting a status, so the commit keeps the status it had. The action
treats everything a pull request carries (titles, branches, commit messages, comments) as data: none of it reaches a
shell, a step output or the log.

## License

[MIT](LICENSE)
