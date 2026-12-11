#!/bin/bash

# Copyright (c) 2026 Alex313031.

# Pulls the latest changes into the projects cloned into src/.
#
# A stand-in for `gclient sync`, for the projects you cloned there by hand
# and work on: when nothing is changed in one, and all you want is what was
# pushed from another machine. Each directory directly under src/ is pulled,
# but only if
#
#   1. it is a git repository of its own,
#   2. it is on a branch (gclient sync leaves a checkout detached, and such
#      a checkout is gclient's to move, not this script's),
#   3. it has no changes to tracked files, staged or not.
#
# Everything else is left alone, with a line saying why. For each one
# pulled it prints where it is, the commit it was at and the commit it is
# at now. The pull is
# --ff-only: a branch with commits that were never pushed is left as it is
# when the remote has moved too, and never merged or rebased for you.
#
#   ./sync_src.sh         pull
#   ./sync_src.sh -n      only say what would be pulled
#
# Plain bash and git, so that it also runs in the Git Bash of Windows XP.

HERE=$( cd -- "$( dirname -- "${BASH_SOURCE[0]}" )" > /dev/null 2>&1 && pwd )
SRC="$HERE/src"

DRY_RUN=0
case "${1:-}" in
  "") ;;
  -n|--dry-run) DRY_RUN=1 ;;
  -h|--help) sed -n '5,25s/^# \{0,1\}//p' "${BASH_SOURCE[0]}"; exit 0 ;;
  *) echo "usage: sync_src.sh [-n|--dry-run]" >&2; exit 2 ;;
esac

command -v git > /dev/null 2>&1 || { echo "sync_src.sh: git not found" >&2; exit 1; }
[ -d "$SRC" ] || { echo "sync_src.sh: no src directory in $HERE" >&2; exit 1; }

# Colors, when the output is a terminal: each directory in green, the
# labels in cyan, what follows them in bold white, skips in yellow,
# failures in red.
if [ -t 1 ] && [ -z "${NO_COLOR:-}" ]; then
  GREEN=$'\033[32m'
  CYAN=$'\033[36m'
  WHITE=$'\033[1;37m'
  YELLOW=$'\033[33m'
  RED=$'\033[1;31m'
  RESET=$'\033[0m'
else
  GREEN="" CYAN="" WHITE="" YELLOW="" RED="" RESET=""
fi

updated=0
current=0
skipped=0
failed=0

# field <label> <text>: one line of what is known about a repository.
field() {
  printf '  %s%s%s  %s%s%s\n' "$CYAN" "$1" "$RESET" "$WHITE" "$2" "$RESET"
}

skip() {
  printf '%s%s%s\n  %sskipped: %s%s\n' "$GREEN" "$dir" "$RESET" \
    "$YELLOW" "$1" "$RESET"
  skipped=$((skipped + 1))
}

# commit <revision>: its short hash and the first line of its message.
commit() {
  git -C "$dir" log -1 --format='%h %s' "$1"
}

for dir in "$SRC"/*/; do
  [ -d "$dir" ] || continue
  dir=${dir%/}

  # What comes with gn-legacy itself, such as the example program
  # src/pepatcher, is not a project to sync: pulling gn-legacy updates it.
  # Passed over without a word.
  if [ -n "$(git -C "$HERE" ls-files -- "src/${dir##*/}" 2> /dev/null | head -n 1)" ]; then
    continue
  fi

  # 1. A repository of its own. Asking git is not enough: in a plain
  # directory it would find the gn-legacy checkout above and answer for that.
  if [ ! -e "$dir/.git" ]; then
    skip "not a git repository"
    continue
  fi

  # 2. On a branch.
  branch=$(git -C "$dir" symbolic-ref -q --short HEAD)
  if [ -z "$branch" ]; then
    skip "detached HEAD"
    continue
  fi

  # 3. Nothing changed. Files git does not track do not count: a pull that
  # would write over one stops by itself.
  changes=$(git -C "$dir" status --porcelain --untracked-files=no) || {
    skip "git status failed"
    continue
  }
  if [ -n "$changes" ]; then
    skip "uncommitted changes"
    continue
  fi

  # A branch that tracks nothing has nowhere to pull from.
  if ! git -C "$dir" rev-parse -q --verify "@{upstream}" > /dev/null 2>&1; then
    skip "branch $branch has no upstream"
    continue
  fi

  before=$(git -C "$dir" rev-parse HEAD)
  printf '%s%s%s\n' "$GREEN" "$dir" "$RESET"
  field "Branch:" "$branch"
  field "was at:" "$(commit "$before")"

  if [ "$DRY_RUN" -eq 1 ]; then
    printf '  would pull\n'
    continue
  fi

  if output=$(git -C "$dir" pull --ff-only 2>&1); then
    after=$(git -C "$dir" rev-parse HEAD)
    if [ "$before" = "$after" ]; then
      field "now at:" "$(commit "$after") (already up to date)"
      current=$((current + 1))
    else
      field "now at:" "$(commit "$after")"
      updated=$((updated + 1))
    fi
  else
    field "now at:" "$(commit HEAD)"
    printf '  %sPULL FAILED:\n' "$RED"
    printf '%s\n' "$output" | sed 's/^/    /'
    printf '%s' "$RESET"
    failed=$((failed + 1))
  fi
done

[ "$DRY_RUN" -eq 1 ] && exit 0

echo
if [ "$failed" -gt 0 ]; then
  echo "$updated updated, $current up to date, $skipped skipped, $RED$failed failed$RESET"
else
  echo "$updated updated, $current up to date, $skipped skipped, 0 failed"
fi
[ "$failed" -eq 0 ]
