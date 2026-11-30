#!/usr/bin/env bash
# pr-touches.sh: say whether a list of changed files touches anything a workflow covers.
#
# Reads file names on standard input, one per line, and takes shell glob patterns as arguments
# (`*` matches `/` too, so `Sources/*` is everything under Sources). Exits 0 if any name matches any
# pattern, 1 if none does (also when there are no names).
#
# Used by the `scope` job of the `tests` and `code-style` workflows. Those two are required checks on
# `main`, and a workflow that GitHub skips for its path filter never reports its check, so a pull
# request that changes only docs would wait for them for ever. The workflows therefore always run on
# a pull request, and this script decides whether their real job is needed. The patterns it is given
# are the ones that used to be the workflows' `paths:` filter.

set -euo pipefail

if [ "$#" -eq 0 ]; then
  echo "usage: pr-touches.sh PATTERN... < file-names" >&2
  exit 2
fi

while IFS= read -r name; do
  [ -n "$name" ] || continue
  for pattern in "$@"; do
    # The pattern is meant to be a glob, so it is deliberately unquoted.
    # shellcheck disable=SC2254
    case "$name" in
      $pattern) exit 0 ;;
    esac
  done
done

exit 1
