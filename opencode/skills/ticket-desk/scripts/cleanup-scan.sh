#!/usr/bin/env bash
# List ticket worktrees whose branch is merged into origin/master.
# Read-only: prints KEY<TAB>branch<TAB>path. Never deletes anything.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

MAIN="$ROOT/$MAIN_DIR"
MERGED="$(git -C "$MAIN" branch --merged origin/master --format='%(refname:short)')"

git -C "$MAIN" worktree list --porcelain | awk -v main="$MAIN" '
  function flush() {
    if (path != "" && branch != "" && path != main) print path "\t" branch
    path=""; branch=""
  }
  /^worktree / { flush(); path=substr($0, 10) }
  /^branch / { branch=$2; sub("^refs/heads/", "", branch) }
  /^$/ { flush() }
  END { flush() }
' | while IFS=$'\t' read -r path branch; do
  if grep -Fxq "$branch" <<<"$MERGED"; then
    key="$(basename "$path" | sed -E 's/^(PE-[0-9]+).*/\1/')"
    printf '%s\t%s\t%s\n' "$key" "$branch" "$path"
  fi
done
