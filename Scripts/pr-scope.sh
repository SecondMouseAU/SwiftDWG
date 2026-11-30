#!/usr/bin/env bash
# pr-scope.sh: say whether a pull request changes anything a workflow covers.
#
# Takes shell glob patterns as arguments (`*` matches `/` too, so `Sources/*` is everything under
# Sources) and writes `relevant=true` or `relevant=false` to $GITHUB_OUTPUT. On a pull request it
# lists the changed files with `gh api`; on any other event it says `relevant=true`.
#
# Used by the `scope` job of the `tests` and `code-style` workflows. Both are required checks on
# `main`, and a workflow that GitHub skips for its path filter never reports its check, so a pull
# request that changes only docs would wait for them for ever. The workflows therefore always run on
# a pull request, and this script decides whether the real job is needed. The patterns it is given
# are the workflow's own list of what it covers, which is also its `push` filter; a test compares
# the two lists.
#
# It fails closed. `relevant=false` is written only after the whole file list has been read, a last
# line without a newline included, and none of it matched, so a failed `gh api`, a missing token or
# any other error ends the script with a non-zero status and no output. The `scope` job then fails,
# and the real job runs because its `if:` treats a `scope` that did not succeed as "run".
# `Tests/SwiftDWGTests/PullRequestScopeTests.swift` holds this.
#
# Needs in the environment on a pull request: GH_TOKEN, GITHUB_REPOSITORY, PR_NUMBER.

set -euo pipefail

if [ "$#" -eq 0 ]; then
  echo "usage: pr-scope.sh PATTERN..." >&2
  exit 2
fi

: "${GITHUB_OUTPUT:?GITHUB_OUTPUT is not set}"

# GitHub lists at most 3000 files of a pull request. At that many the list may be cut short, so it
# cannot show that nothing relevant changed.
limit=3000

relevant=true

if [ "${GITHUB_EVENT_NAME:-}" = "pull_request" ]; then
  : "${GITHUB_REPOSITORY:?GITHUB_REPOSITORY is not set}"
  : "${PR_NUMBER:?PR_NUMBER is not set}"

  files="$(mktemp)"
  trap 'rm -f "$files"' EXIT

  # Read into a file first: a failure of `gh api` must end the script, which it would not do as the
  # left side of a pipe or as an `if` condition. A renamed file is listed by its new name and its
  # old one, since moving a file out of Sources changes the build too.
  gh api "repos/$GITHUB_REPOSITORY/pulls/$PR_NUMBER/files" --paginate \
    --jq '.[] | .filename, (.previous_filename // empty)' > "$files"

  # `grep -c ''` counts a last line without a newline, which `wc -l` does not. It exits 1 on an
  # empty list, which is a count of 0.
  count="$(grep -c '' "$files" || true)"

  touches() {
    local name pattern
    # `|| [ -n "$name" ]` keeps a last line that has no newline: `read` fails on it.
    while IFS= read -r name || [ -n "$name" ]; do
      [ -n "$name" ] || continue
      for pattern in "$@"; do
        # The pattern is meant to be a glob, so it is deliberately unquoted.
        # shellcheck disable=SC2254
        case "$name" in
          $pattern) return 0 ;;
        esac
      done
    done < "$files"
    return 1
  }

  if [ "$count" -ge "$limit" ] || touches "$@"; then
    relevant=true
  else
    relevant=false
    echo "No changed file matches a pattern this workflow covers, so there is nothing to check." >&2
  fi
fi

echo "relevant=$relevant" >> "$GITHUB_OUTPUT"
