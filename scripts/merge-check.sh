#!/usr/bin/env bash
# Check whether branches merge cleanly, without touching the working tree.
# Usage: bash merge-check.sh [--pairs] <base> <branch>...   (run in any checkout)
# Fetches origin/<base> once, then runs `git merge-tree` for each branch
# against origin/<base>; with --pairs (first argument) also for every pair of
# the given branches against each other.
# Output, one line per check:
#   clean  <a> <- <b>
#   CONFLICT <a> <- <b>: file1 file2
#   ERROR <ref>: not a valid ref   (or: git fetch failed, for origin/<base>)
# Exit: 0 all clean, 1 any conflict, 2 usage error, failed fetch, bad ref or old git.
# Requires git 2.38+ (merge-tree --write-tree). bash 3.2 compatible.
set -u

pairs=0
if [ "${1:-}" = "--pairs" ]; then
  pairs=1
  shift
fi
if [ "$#" -lt 2 ]; then
  echo "Usage: bash merge-check.sh [--pairs] <base> <branch>..." >&2
  exit 2
fi
base="$1"
shift

if ! git rev-parse --git-dir >/dev/null 2>&1; then
  echo "ERROR: not inside a git repository" >&2
  exit 2
fi

# merge-tree --write-tree needs git 2.38+; an old git rejects the flag.
if git merge-tree --write-tree HEAD HEAD >/dev/null 2>&1; then :; else
  if ! git rev-parse -q --verify HEAD >/dev/null 2>&1; then
    echo "ERROR: repository has no commits" >&2
    exit 2
  fi
  echo "ERROR: git merge-tree --write-tree is not supported; need git 2.38+ (have $(git --version))" >&2
  exit 2
fi

# A stale origin/<base> would report "clean" for a branch that conflicts, so stop.
if ! git fetch -q origin "$base"; then
  echo "ERROR origin/$base: git fetch failed; not checking against a stale base"
  exit 2
fi

bad=0
for ref in "origin/$base" "$@"; do
  if ! git rev-parse --verify -q "$ref^{commit}" >/dev/null 2>&1; then
    echo "ERROR $ref: not a valid ref"
    bad=1
  fi
done
[ "$bad" -eq 0 ] || exit 2

status=0

# check <a> <b>: merge b into a, print one line, set status=1 on conflict.
check() {
  out="$(git merge-tree --write-tree --name-only "$1" "$2" 2>&1)"
  rc=$?
  if [ "$rc" -eq 0 ]; then
    echo "clean  $1 <- $2"
  elif [ "$rc" -eq 1 ]; then
    # Line 1 is the tree id; file names follow until the first empty line.
    files="$(printf '%s\n' "$out" | sed '1d;/^$/,$d' | tr '\n' ' ')"
    echo "CONFLICT $1 <- $2: ${files% }"
    [ "$status" -eq 2 ] || status=1
  else
    echo "ERROR $1 <- $2: merge-tree failed: $(printf '%s' "$out" | head -n 1)"
    status=2
  fi
}

for b in "$@"; do
  check "origin/$base" "$b"
done

if [ "$pairs" -eq 1 ]; then
  for a in "$@"; do
    for b in "$@"; do
      # Merge is symmetric for conflicts: check each unordered pair once.
      [ "$a" \< "$b" ] || continue
      check "$a" "$b"
    done
  done
fi

exit "$status"
