# Contributing

Thank you for helping.

## Before you start

- For anything larger than a fix, open an issue first and describe the problem, so we can agree on the approach.
- Security problems: see [SECURITY.md](SECURITY.md), not an issue.

## Setting up

With [Nix](https://nixos.org/), `nix develop` gives a shell with bash, jq, shellcheck and actionlint;
`nix flake check` runs everything CI runs. Without Nix, you need bash, jq and shellcheck.

```sh
bash tests/run.sh
shellcheck status tests/run.sh
```

## How it works

`status` is the whole program: it reads the pull request, its commits (only with `trusted-apps`), its files (only
with `trusted-paths`) and its comments, and sets one commit status. `action.yml` passes the inputs to it as
environment variables. `tests/run.sh` runs it against a fake `gh` that answers from fixture pull requests.

`tests/recorded/` holds real Codex comments from public repositories, as the API returned them, listed in
`index.tsv` with the status each sets. When Codex changes its comment format, record a new one:

```sh
gh api repos/<owner>/<repo>/issues/comments/<id> > tests/recorded/<repo>-<pr>-<id>.json
```

and add its row.

## Changes

- Tests test behaviour: a pull request's shape in, the status out. A change in behaviour comes with a case.
- What a pull request carries stays jq input: never a shell word, a step output or a log line.
- A change users notice adds an entry under `Unreleased` in [CHANGELOG.md](CHANGELOG.md), and updates the README.
- [Conventional Commits](https://www.conventionalcommits.org/en/v1.0.0/); one concern per pull request; merged with
  a merge commit.

## Releases

A release is a tag `vX.Y.Z` on `main` and the matching changelog heading. Tags never move.
