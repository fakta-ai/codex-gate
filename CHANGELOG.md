# Changelog

All notable changes are listed here. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and
versions follow [Semantic Versioning](https://semver.org/).

## [Unreleased]

## [1.1.0] - 2026-12-04

### Added

- `trusted-paths` entries may be globs: `*` matches within one path segment, `**` across segments, and `**/` any
  number of leading folders, none included. A path without `*` still matches only itself.

## [1.0.0] - 2026-12-04

### Added

- The action: sets the commit status `codex` on a pull request's head commit, `success` once Codex's summary comment
  says it finished reviewing that commit, `pending` until then, `error` when the summary's review state can't be read.
- `trusted-apps` and `trusted-paths`: an App's pull request whose every commit is its own and signed by GitHub passes
  without a review, optionally only when it changes nothing but the listed paths.
- `merge-queue-app` and `merge-queue-prefix`: a merge queue's draft pull request passes without a review.
- `dry-run`: decide and print without setting a status.

[Unreleased]: https://github.com/fakta-ai/codex-gate/compare/v1.1.0...HEAD
[1.1.0]: https://github.com/fakta-ai/codex-gate/compare/v1.0.0...v1.1.0
[1.0.0]: https://github.com/fakta-ai/codex-gate/releases/tag/v1.0.0
