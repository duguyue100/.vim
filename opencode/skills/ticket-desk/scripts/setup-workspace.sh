#!/usr/bin/env bash
# Prepare a workspace folder for ticket-desk: .ticket-desk/bookkeeping.md + config.
# Usage: setup-workspace.sh [--main-dir main] [--install-script install.sh] [--jira-base-url URL]
set -euo pipefail

SKILL_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ROOT="$(pwd)"
MAIN_DIR="main"
INSTALL_SCRIPT="install.sh"
JIRA_BASE_URL="https://latticeflow-ai.atlassian.net/browse"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --main-dir) MAIN_DIR="$2"; shift 2 ;;
    --install-script) INSTALL_SCRIPT="$2"; shift 2 ;;
    --jira-base-url) JIRA_BASE_URL="$2"; shift 2 ;;
    -h|--help) sed -n '2,3p' "$0"; exit 0 ;;
    *) echo "unknown option: $1" >&2; exit 1 ;;
  esac
done

STATE_DIR="$ROOT/.ticket-desk"
mkdir -p "$STATE_DIR"
CONF="$STATE_DIR/config"
if [[ ! -f "$CONF" ]]; then
  cat >"$CONF" <<EOF
# ticket-desk workspace config
MAIN_DIR=$MAIN_DIR
INSTALL_SCRIPT=$INSTALL_SCRIPT
JIRA_BASE_URL=$JIRA_BASE_URL
EOF
  echo "wrote $CONF"
else
  echo "kept existing $CONF"
fi

if [[ ! -f "$STATE_DIR/bookkeeping.md" ]]; then
  TICKET_DESK_ROOT="$ROOT" "${TICKET_DESK_PYTHON:-python3}" "$SKILL_DIR/scripts/board.py" init
  echo "created $STATE_DIR/bookkeeping.md"
else
  echo "kept existing $STATE_DIR/bookkeeping.md"
fi

status=0
[[ -e "$ROOT/$MAIN_DIR/.git" ]] || { echo "warn: $ROOT/$MAIN_DIR is not a git repo; pass --main-dir" >&2; status=1; }
[[ -f "$ROOT/$INSTALL_SCRIPT" ]] || { echo "warn: $ROOT/$INSTALL_SCRIPT not found; pass --install-script" >&2; status=1; }
for dep in git gh opencode rex uv jq python3; do
  command -v "$dep" >/dev/null 2>&1 || { echo "warn: missing command: $dep" >&2; status=1; }
done
if command -v gh >/dev/null 2>&1 && ! gh auth status >/dev/null 2>&1; then
  echo "warn: gh is not authenticated (run gh auth login)" >&2
  status=1
fi
if [[ $status -eq 0 ]]; then
  echo "ticket-desk ready in $ROOT"
else
  echo "ticket-desk workspace created with warnings; fix the items above"
fi
