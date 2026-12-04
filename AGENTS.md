# Working on codex-gate

For anyone changing this repository, people and coding agents alike. [CONTRIBUTING.md](CONTRIBUTING.md) has the same
rules for people; this file is the short form.

## Build and check

```sh
nix develop          # bash, jq, shellcheck, actionlint
bash tests/run.sh
shellcheck status tests/run.sh
nix flake check      # all of the above
```

## Rules

- `status` is the program; `action.yml` maps inputs to its environment. Its contract: inputs as in `action.yml`; one
  line of JSON on stdout, `{"sha", "state", "context", "description"}`; exit 0 once a status is decided, 2 on invalid
  configuration, 1 when a GitHub call fails, with nothing set.
- Everything a pull request carries is jq input only: never a shell word, a step output or a log line.
- The token comes only from the `token` input, passed as `GH_TOKEN`; it is never printed.
- Tests test behaviour against the fake `gh` in `tests/run.sh`; real Codex comments live in `tests/recorded/`.
- Docs say what is true now. A change in behaviour updates the README and `CHANGELOG.md` in the same pull request.
- Conventional Commits; merge commits; one concern per pull request.
