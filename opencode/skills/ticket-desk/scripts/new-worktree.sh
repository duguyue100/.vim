#!/usr/bin/env bash
# Create or resume a PE ticket worktree and install its uv environment.
# Usage: new-worktree.sh <PE-key> <title> [branch]
# Resumes: an existing local worktree for the key, a local branch, or a remote
# origin/PE-key-* branch. Otherwise creates a fresh branch from origin/master.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

if [[ $# -lt 2 ]]; then
  echo "usage: new-worktree.sh <PE-key> <title> [branch]" >&2
  exit 1
fi
KEY="$1"
TITLE="$2"
BRANCH_ARG="${3:-}"
if [[ ! "$KEY" =~ ^PE-[0-9]+$ ]]; then
  echo "error: ticket key must look like PE-123, got '$KEY'" >&2
  exit 1
fi

if [[ ! -d "$MAIN/.git" && ! -f "$MAIN/.git" ]]; then
  echo "error: expected git repo at $MAIN (set MAIN_DIR in .agents/ticket-desk.conf)" >&2
  exit 1
fi

existing_worktree_for_key() {
  git -C "$MAIN" worktree list --porcelain | awk -v key="$KEY" '
    /^worktree / { path=substr($0, 10) }
    /^$/ { if (path != "") { n=split(path, p, "/"); if (index(p[n], key "-") == 1) print path }; path="" }
    END { if (path != "") { n=split(path, p, "/"); if (index(p[n], key "-") == 1) print path } }
  ' | head -n1
}

DIR="$(existing_worktree_for_key)"
if [[ -n "$DIR" && -e "$DIR/.git" ]]; then
  echo "reusing local worktree $DIR" >&2
else
  if [[ -n "$(git -C "$MAIN" status --porcelain)" ]]; then
    echo "error: $MAIN has uncommitted changes; clean it first" >&2
    exit 1
  fi
  git -C "$MAIN" fetch origin >&2

  SLUG="$(printf '%s' "$TITLE" \
    | tr '[:upper:]' '[:lower:]' \
    | sed -E 's/[^a-z0-9]+/-/g; s/^-+//; s/-+$//' \
    | cut -d- -f1-5)"
  [[ -n "$SLUG" ]] || SLUG="ticket"
  BRANCH="${BRANCH_ARG:-$KEY-$SLUG}"

  # No branch given: if a remote branch for this ticket exists, resume it.
  if [[ -z "$BRANCH_ARG" ]] \
    && ! git -C "$MAIN" show-ref --verify --quiet "refs/heads/$BRANCH" \
    && ! git -C "$MAIN" show-ref --verify --quiet "refs/remotes/origin/$BRANCH"; then
    REMOTES="$(git -C "$MAIN" for-each-ref --format='%(refname:short)' "refs/remotes/origin/$KEY-*")"
    REMOTE_COUNT="$(printf '%s\n' "$REMOTES" | grep -c . || true)"
    if [[ "$REMOTE_COUNT" == "1" ]]; then
      BRANCH="${REMOTES#origin/}"
      echo "found remote branch, resuming $BRANCH" >&2
    elif [[ "$REMOTE_COUNT" -gt 1 ]]; then
      echo "error: multiple remote branches for $KEY: $(printf '%s' "$REMOTES" | tr '\n' ' '); pass the branch explicitly" >&2
      exit 1
    fi
  fi

  DIRNAME="$BRANCH"
  if [[ "$DIRNAME" != "$KEY"-* ]]; then
    DIRNAME="$KEY-$(printf '%s' "$BRANCH" | tr '/' '-')"
  fi
  DIR="$ROOT/$DIRNAME"
  if [[ -e "$DIR" ]]; then
    echo "error: $DIR exists but is not a git worktree" >&2
    exit 1
  fi

  if git -C "$MAIN" show-ref --verify --quiet "refs/heads/$BRANCH"; then
    echo "attaching existing local branch $BRANCH" >&2
    git -C "$MAIN" worktree add "$DIR" "$BRANCH" >&2
  elif git -C "$MAIN" show-ref --verify --quiet "refs/remotes/origin/$BRANCH"; then
    echo "checking out remote branch origin/$BRANCH" >&2
    git -C "$MAIN" worktree add --track -b "$BRANCH" "$DIR" "origin/$BRANCH" >&2
  else
    echo "creating new branch $BRANCH from origin/master" >&2
    git -C "$MAIN" worktree add --no-track -b "$BRANCH" "$DIR" origin/master >&2
  fi
fi

if [[ ! -d "$DIR/.venv" ]]; then
  INSTALL_PATH="$ROOT/$INSTALL_SCRIPT"
  if [[ ! -f "$INSTALL_PATH" ]]; then
    echo "error: missing $INSTALL_PATH (set INSTALL_SCRIPT in .agents/ticket-desk.conf)" >&2
    exit 1
  fi
  echo "creating .venv (Python 3.12) and installing in $DIR" >&2
  (
    cd "$DIR"
    uv venv --python 3.12
    # shellcheck disable=SC1091
    source .venv/bin/activate
    bash "$INSTALL_PATH"
  ) >&2
fi

printf '%s\n' "$DIR"
