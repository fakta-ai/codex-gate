#!/usr/bin/env bash
# Runs ./status against a fake GitHub API that answers from fixture pull requests, their commits, files and comments in
# the shape GitHub's REST API gives them, and reads back the status it sets. Needs bash and jq.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
fail_test() { echo "FAIL: $1" >&2; exit 1; }

mkdir -p "$work/bin"
# The API: the pull request, its commits, files and comments from $FIXTURE; a status is appended to $FIXTURE/statuses
# as "<commit> <body>". Only what the action's token needs: read the pull request (pull-requests: read), its comments
# (issues: read), set a commit status (statuses: write); anything else is refused as GitHub refuses it.
# $FIXTURE/refuse names one more path to refuse.
cat > "$work/bin/gh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
[ "$1" = api ] || exit 2
shift
filter=. method=GET input=
while [ $# -gt 0 ]; do
  case $1 in
    --paginate|--silent) ;;
    --jq) filter=$2; shift ;;
    -X) method=$2; shift ;;
    --input) input=$2; shift ;;
    *) path=$1 ;;
  esac
  shift
done
refuse() { echo "gh: Resource not accessible by integration (HTTP 403): $method $path" >&2; exit 1; }
[ "$path" != "$(cat "$FIXTURE/refuse" 2> /dev/null)" ] || refuse
case $method:$path in
  GET:repos/octo/widgets/pulls/7) jq -r "$filter" "$FIXTURE/pull.json" ;;
  GET:'repos/octo/widgets/pulls/7/commits?per_page=100') jq -c "$filter" "$FIXTURE/commits.json" ;;
  GET:'repos/octo/widgets/pulls/7/files?per_page=100') jq -c "$filter" "$FIXTURE/files.json" ;;
  GET:repos/octo/widgets/issues/7/comments) jq -c "$filter" "$FIXTURE/comments.json" ;;
  POST:repos/octo/widgets/statuses/*)
    [ "$input" = - ] || refuse
    printf '%s %s\n' "${path##*/}" "$(jq -c .)" >> "$FIXTURE/statuses" ;;
  *) refuse ;;
esac
EOF
chmod +x "$work/bin/gh"

export TRUSTED_APPS='renovate[bot] 29139614'
base=1111111111111111111111111111111111111111
# a commit: its id, its parents (space-separated), then a jq program changing the shape GitHub gives a commit an App
# made through the API: author renovate[bot], committer web-flow, signature verified
commit() {
  jq -nc --arg sha "$1" --arg parents "$2" '{sha: $sha, parents: ($parents | split(" ") | map({sha: .})),
    author: {login: "renovate[bot]", id: 29139614, type: "Bot"},
    committer: {login: "web-flow", id: 19864447, type: "User"},
    commit: {author: {name: "renovate[bot]", email: "29139614+renovate[bot]@users.noreply.github.com"},
      committer: {name: "GitHub", email: "noreply@github.com"}, message: "chore(deps): update modules",
      verification: {verified: true, reason: "valid"}}}' | jq -c "${3:-.}"
}
person='.author = {login: "octocat", id: 583231, type: "User"} | .commit.author = {name: "Octo", email: "o@example.com"}'
list() { jq -sc . <<< "$(printf '%s\n' "$@")"; }
files() { jq -cn '$ARGS.positional | map({filename: .})' --args "$@"; }
# a pull request whose head is $1 with the commits $2 (a JSON array, as the commits endpoint answers); its count of
# commits is $3, by default the array's length. COMMENTS are its comments, FILES its changed files (default one,
# go.sum), REFUSE a path the API refuses, PULL a jq program changing the pull request. Prints the status set, or nothing
pull() {
  local fixture
  fixture=$(mktemp -d "$work/case.XXXXXX")
  local changed=${FILES:-$(files go.sum)}
  jq -n --arg head "$1" --argjson commits "$2" --arg count "${3:-}" --argjson files "$changed" '{number: 7,
    user: {login: "renovate[bot]", id: 29139614, type: "Bot"},
    head: {sha: $head, ref: "renovate/modules", repo: {full_name: "octo/widgets"}},
    changed_files: ($files | length),
    commits: (if $count == "" then ($commits | length) else ($count | tonumber) end)}' | jq "${PULL:-.}" \
    > "$fixture/pull.json"
  printf '%s\n' "$2" > "$fixture/commits.json"
  printf '%s\n' "$changed" > "$fixture/files.json"
  printf '%s\n' "${COMMENTS:-[]}" > "$fixture/comments.json"
  [ -z "${REFUSE:-}" ] || printf '%s' "$REFUSE" > "$fixture/refuse"
  FIXTURE="$fixture" PATH="$work/bin:$PATH" GH_TOKEN=fixture REPO=octo/widgets PR=7 \
    "$root/status" > /dev/null 2>&1 || true
  cat "$fixture/statuses" 2> /dev/null || true
}
expect() { # name, the commit, the wanted state, the status line
  if [ "$(cut -d' ' -f1 <<< "$4")" != "$2" ] \
    || [ "$(cut -d' ' -f2- <<< "$4" | jq -r 'select(.context == "codex") | .state' 2> /dev/null)" != "$3" ]; then
    fail_test "$1: got '$4'"
  fi
  echo "PASS: $1"
}

a=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa b=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb

# trusted Apps
expect "a trusted App's one commit, signed by GitHub, passes without Codex" "$a" success \
  "$(pull "$a" "$(list "$(commit "$a" "$base")")")"
expect "a trusted App's two commits, each signed by GitHub, pass without Codex" "$b" success \
  "$(pull "$b" "$(list "$(commit "$a" "$base")" "$(commit "$b" "$a")")")"
expect "with no trusted Apps, an App's commits wait for Codex" "$a" pending \
  "$(TRUSTED_APPS='' REFUSE='repos/octo/widgets/pulls/7/commits?per_page=100' pull "$a" "$(list "$(commit "$a" "$base")")")"
expect "a person's commit on top of the App's (a merge of the default branch) waits for Codex" "$b" pending \
  "$(pull "$b" "$(list "$(commit "$a" "$base")" "$(commit "$b" "$a $base" "$person")")")"
expect "the App's commit on top of a person's waits for Codex" "$b" pending \
  "$(pull "$b" "$(list "$(commit "$a" "$base" "$person")" "$(commit "$b" "$a")")")"
expect "a commit with the App's address as author, unsigned, waits for Codex" "$a" pending \
  "$(pull "$a" "$(list "$(commit "$a" "$base" '.committer = .author | .commit.committer = .commit.author
    | .commit.verification = {verified: false, reason: "unsigned"}')")")"
expect "a commit with the App's address as author, signed by its committer's own key, waits for Codex" "$a" pending \
  "$(pull "$a" "$(list "$(commit "$a" "$base" '.committer = {login: "octocat", id: 583231, type: "User"}
    | .commit.committer = {name: "Octo", email: "o@example.com"}')")")"
expect "a commit naming GitHub as committer whose signature GitHub doesn't verify waits for Codex" "$a" pending \
  "$(pull "$a" "$(list "$(commit "$a" "$base" '.commit.verification = {verified: false, reason: "bad_email"}')")")"
expect "a commit verified for another reason than a valid signature waits for Codex" "$a" pending \
  "$(pull "$a" "$(list "$(commit "$a" "$base" '.commit.verification.reason = "unknown_key"')")")"
expect "an account named like the App, but not its id, waits for Codex" "$a" pending \
  "$(pull "$a" "$(list "$(commit "$a" "$base" '.author.id = 4242')")")"
expect "the App's id under another login waits for Codex" "$a" pending \
  "$(pull "$a" "$(list "$(commit "$a" "$base" '.author.login = "renovate-fork[bot]"')")")"
expect "a commit whose author GitHub links to no account waits for Codex" "$a" pending \
  "$(pull "$a" "$(list "$(commit "$a" "$base" '.author = null')")")"
expect "another App's commits, signed by GitHub, wait for Codex" "$a" pending \
  "$(pull "$a" "$(list "$(commit "$a" "$base" '.author = {login: "dependabot[bot]", id: 49699333, type: "Bot"}')")")"
expect "the second of two trusted Apps passes too" "$a" success \
  "$(TRUSTED_APPS=$'renovate[bot] 29139614\n  dependabot[bot]   49699333  \n' pull "$a" \
    "$(list "$(commit "$a" "$base" '.author = {login: "dependabot[bot]", id: 49699333, type: "Bot"}')")")"

# the commits judged are the head's own
expect "a push while the commits are read (the list holds a person's commit after the head) waits" "$a" pending \
  "$(pull "$a" "$(list "$(commit "$a" "$base")" "$(commit "$b" "$a" "$person")")" 1)"
expect "a force push while the commits are read (the list doesn't hold the head) waits" "$a" pending \
  "$(pull "$a" "$(list "$(commit "$b" "$base")")")"
expect "a list holding a commit the head doesn't reach waits" "$a" pending \
  "$(pull "$a" "$(list "$(commit "$a" "$base")" "$(commit "$b" "$base")")")"
expect "a list holding one commit twice waits" "$a" pending \
  "$(pull "$a" "$(list "$(commit "$a" "$base")" "$(commit "$a" "$base")")" 2)"
expect "a pull request with more commits than GitHub listed (at most 250) waits" "$a" pending \
  "$(pull "$a" "$(list "$(commit "$a" "$base")")" 300)"
expect "a pull request whose commits came back empty waits" "$a" pending "$(pull "$a" '[]' 0)"
got=$(REFUSE='repos/octo/widgets/pulls/7/commits?per_page=100' pull "$a" "$(list "$(commit "$a" "$base")")")
[ -z "$got" ] || fail_test "a refused read of the commits: got '$got'"
echo "PASS: a refused read of the commits sets no status"

# trusted paths
mine=$(list "$(commit "$a" "$base")")
export TRUSTED_PATHS=$'flake.lock\n  go.sum  \n'
expect "with trusted paths, the App changing only those paths passes" "$a" success \
  "$(FILES=$(files flake.lock go.sum) pull "$a" "$mine")"
expect "with trusted paths, the App changing another file as well waits for Codex" "$a" pending \
  "$(FILES=$(files flake.lock main.go) pull "$a" "$mine")"
expect "with trusted paths, the App moving another file onto a trusted path waits for Codex" "$a" pending \
  "$(FILES='[{"filename": "flake.lock", "previous_filename": "flake.nix"}]' pull "$a" "$mine")"
expect "with trusted paths, files listed fewer than the pull request counts waits for Codex" "$a" pending \
  "$(FILES=$(files flake.lock) PULL='.changed_files = 2' pull "$a" "$mine")"
expect "with trusted paths, a person changing only those paths waits for Codex" "$a" pending \
  "$(FILES=$(files flake.lock) pull "$a" "$(list "$(commit "$a" "$base" "$person")")")"
expect "with trusted paths, a path that only contains a trusted one waits for Codex" "$a" pending \
  "$(FILES=$(files sub/flake.lock) pull "$a" "$mine")"
expect "with trusted paths, a name that adds a final newline to a trusted one waits for Codex" "$a" pending \
  "$(FILES=$(files $'flake.lock\n') pull "$a" "$mine")"
expect "with trusted paths, a name with a trusted one after a newline waits for Codex" "$a" pending \
  "$(FILES=$(files $'x\nflake.lock') pull "$a" "$mine")"
# globs: `*` within one segment, `**` across segments, `**/` none or more leading folders
export TRUSTED_PATHS=$'**/CHANGELOG.md\npackages/*/package.json\ndocs/**\n.release-please-manifest.json'
expect "with a ** glob, the App changing the root's and nested files it matches passes" "$a" success \
  "$(FILES=$(files CHANGELOG.md a/b/CHANGELOG.md packages/web/package.json docs/x/y.md .release-please-manifest.json) \
    pull "$a" "$mine")"
expect "with globs, a name that adds a final newline to a matching one waits for Codex" "$a" pending \
  "$(FILES=$(files $'a/CHANGELOG.md\n') pull "$a" "$mine")"
expect "with globs, ** and **/ match a name with a newline in their part" "$a" success \
  "$(FILES=$(files $'docs/a\nb.md' $'a\nb/CHANGELOG.md') pull "$a" "$mine")"
expect "with a * glob, a file deeper than its one segment waits for Codex" "$a" pending \
  "$(FILES=$(files packages/web/sub/package.json) pull "$a" "$mine")"
expect "with globs, a name that only ends like a trusted one waits for Codex" "$a" pending \
  "$(FILES=$(files a/OLD-CHANGELOG.md) pull "$a" "$mine")"
expect "with globs, a dot is a dot, not any character" "$a" pending \
  "$(FILES=$(files xrelease-please-manifest.json) pull "$a" "$mine")"
expect "with globs, a folder named like a ** prefix but not under it waits for Codex" "$a" pending \
  "$(FILES=$(files docs.md) pull "$a" "$mine")"
export TRUSTED_PATHS=$'flake.lock\n  go.sum  \n'
got=$(FILES=$(files flake.lock) REFUSE='repos/octo/widgets/pulls/7/files?per_page=100' pull "$a" "$mine")
[ -z "$got" ] || fail_test "a refused read of the files: got '$got'"
echo "PASS: a refused read of the files sets no status"
unset TRUSTED_PATHS

# Codex's review of the head
state() { # Codex's summary comment: the commit it names, its status, by $3 (default Codex)
  jq -nc --arg sha "$1" --arg status "$2" --arg by "${3:-chatgpt-codex-connector[bot]}" '[{id: 1, user: {login: $by,
    type: (if $by | endswith("[bot]") then "Bot" else "User" end)},
    body: ("<!-- codex-pull-request-review-summary -->\n<!-- codex-review-state:v1 " + ({code_review: {commit_sha: $sha,
      status: $status}} | tojson) + " -->\n")}]'
}
mine=$(list "$(commit "$a" "$base" "$person")")
expect "a pull request Codex finished reviewing at its head passes" "$a" success \
  "$(COMMENTS=$(state "$a" completed) pull "$a" "$mine")"
expect "a pull request Codex is still reviewing waits" "$a" pending "$(COMMENTS=$(state "$a" running) pull "$a" "$mine")"
expect "a pull request Codex reviewed at an earlier commit waits" "$a" pending \
  "$(COMMENTS=$(state "$b" completed) pull "$a" "$mine")"
expect "a pull request with no review waits" "$a" pending "$(pull "$a" "$mine")"
expect "a review state written by someone other than Codex counts for nothing" "$a" pending \
  "$(COMMENTS=$(state "$a" completed octocat) pull "$a" "$mine")"
expect "a person's commit with the App's, reviewed by Codex at the head, passes" "$b" success \
  "$(COMMENTS=$(state "$b" completed) pull "$b" "$(list "$(commit "$a" "$base")" "$(commit "$b" "$a" "$person")")")"
expect "with no trusted Apps, a reviewed pull request passes without its commits being read" "$a" success \
  "$(TRUSTED_APPS='' REFUSE='repos/octo/widgets/pulls/7/commits?per_page=100' COMMENTS=$(state "$a" completed) \
    pull "$a" "$mine")"

# a dry run decides and sets nothing
got=$(export DRY_RUN=true; COMMENTS=$(state "$a" completed) pull "$a" "$mine")
[ -z "$got" ] || fail_test "a dry run set a status: got '$got'"
echo "PASS: a dry run sets no status"

# a merge queue's draft pull request
export QUEUE_APP='mergify[bot] 37929162' QUEUE_PREFIX=mergify/merge-queue/
queued=$(list "$(commit "$a" "$base" '.author = {login: "mergify[bot]", id: 37929162, type: "Bot"}')")
draft='.draft = true | .user = {login: "mergify[bot]", id: 37929162, type: "Bot"} | .head.ref = "mergify/merge-queue/a7"'
expect "the merge queue's draft passes without Codex" "$a" success \
  "$(PULL=$draft REFUSE='repos/octo/widgets/pulls/7/commits?per_page=100' pull "$a" "$queued")"
expect "without a merge queue configured, its draft waits for Codex" "$a" pending \
  "$(QUEUE_APP='' QUEUE_PREFIX='' PULL=$draft pull "$a" "$queued")"
expect "a person's pull request from a branch under the queue's prefix waits for Codex" "$a" pending \
  "$(PULL='.user = {login: "octocat", id: 583231, type: "User"} | .head.ref = "mergify/merge-queue/a7"' \
    pull "$a" "$mine")"
expect "the queue App's pull request from another branch waits for Codex" "$a" pending \
  "$(PULL="$draft"' | .head.ref = "mergify/bp/main/pr-12"' pull "$a" "$queued")"
expect "a queue branch's pull request from a fork waits for Codex" "$a" pending \
  "$(PULL="$draft"' | .head.repo.full_name = "someone/widgets"' pull "$a" "$queued")"
expect "an account named like the queue App, but not its id, waits for Codex" "$a" pending \
  "$(PULL="$draft"' | .user.id = 4242' pull "$a" "$queued")"
expect "a branch named like the queue's prefix but not under it waits for Codex" "$a" pending \
  "$(PULL="$draft"' | .head.ref = "mergify/merge-queuex"' pull "$a" "$queued")"
expect "the queue's pull request marked ready for review waits for Codex" "$a" pending \
  "$(PULL="$draft"' | .draft = false' pull "$a" "$queued")"
expect "the queue's pull request whose answer names no draft state waits for Codex" "$a" pending \
  "$(PULL="$draft"' | del(.draft)' pull "$a" "$queued")"
unset QUEUE_APP QUEUE_PREFIX

# configuration a caller gets wrong stops before anything is read
invalid() { # name, then NAME=value settings
  local name=$1 got
  shift
  # shellcheck disable=SC2163 # exports each NAME=value argument
  got=$(export "$@"; COMMENTS=$(state "$a" completed) pull "$a" "$mine")
  [ -z "$got" ] || fail_test "$name: got '$got'"
  echo "PASS: $name sets no status"
}
invalid "a trusted App without its id" 'TRUSTED_APPS=renovate[bot]'
invalid "a trusted App whose id isn't a number" 'TRUSTED_APPS=renovate[bot] x1'
invalid "a merge queue App without its prefix" 'QUEUE_APP=mergify[bot] 37929162'
invalid "a merge queue prefix without its App" 'QUEUE_PREFIX=mergify/merge-queue/'
invalid "two merge queue Apps" $'QUEUE_APP=a[bot] 1\nb[bot] 2' 'QUEUE_PREFIX=q/'

# Codex's real comments (recorded/index.tsv): each, alone on a person's pull request at the head the row names, sets
# the row's status
recorded="$root/tests/recorded"
while IFS=$'\t' read -r file _ number id _ head want what; do
  expect "recorded #$number $id, $what: $want" "$head" "$want" \
    "$(COMMENTS=$(jq -sc . "$recorded/$file") pull "$head" "$(list "$(commit "$head" "$base" "$person")")")"
done < <(grep -v '^#' "$recorded/index.tsv")
summary="$recorded/final_pjt-211-7402405894.json" receipt="$recorded/final_pjt-211-7402427226.json"
head=7c0e518aab3253b0fef1e82d4c5159ff25cc2603
mine=$(list "$(commit "$head" "$base" "$person")")
expect "recorded: the summary with the receipt after it passes" "$head" success \
  "$(COMMENTS=$(jq -sc . "$summary" "$receipt") pull "$head" "$mine")"
# a summary in a format this program doesn't know, made from a recorded one, sets error and says why
unknown() { # name, a jq program changing the recorded summary's body, the words the description must hold
  got=$(COMMENTS=$(jq -c "[.body |= ($2)]" "$summary") pull "$head" "$mine")
  expect "$1 sets error" "$head" error "$got"
  cut -d' ' -f2- <<< "$got" | jq -e --arg words "$3" '.description | contains("7402405894") and contains($words)
    and length <= 140' > /dev/null || fail_test "$1: the description doesn't name the problem: '$got'"
  echo "PASS: $1 names the problem"
}
unknown "a summary without its review-state marker" 'sub("<!-- codex-review-state:v1 [^\n]*-->"; "")' \
  "no codex-review-state marker"
unknown "a summary whose marker is version v2" 'sub("codex-review-state:v1"; "codex-review-state:v2")' \
  "review state v2; only v1 is read"
unknown "a summary whose marker names a version not shaped vN" \
  'sub("codex-review-state:v1"; "codex-review-state:next")' "of an unknown version"
unknown "a summary whose marker holds broken JSON" 'sub("\"code_review\":\\{"; "\"code_review\":")' "does not parse"
unknown "a summary whose marker lacks the code review's status" 'sub(",\"status\":\"completed\"\\}"; "}")' \
  "does not parse"
expect "a trusted App's pull request with an unreadable summary still passes without Codex" "$a" success \
  "$(COMMENTS=$(jq -c '[.body |= sub("codex-review-state:v1"; "codex-review-state:v2")]' "$summary") \
    pull "$a" "$(list "$(commit "$a" "$base")")")"
