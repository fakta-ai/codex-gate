# Security

codex-gate decides whether a pull request may merge without a review, so a flaw in it can let unreviewed code merge.
Please report vulnerabilities privately.

## Reporting

Use GitHub's private vulnerability reporting: the **Security** tab of this repository, then **Report a
vulnerability**. Please include what is affected, how to reproduce it, and what an attacker gains. Do not open a
public issue.

You will get an answer within a week. Fixes are released as a new version, with the report credited unless you ask
otherwise.

## Supported versions

The latest release.

## In scope

- A pull request that gets `success` without Codex having reviewed its head commit, when it isn't wholly a trusted
  App's signed commits or a merge queue's draft as the README describes.
- Anything a pull request carries reaching a shell, a step output or the log.
