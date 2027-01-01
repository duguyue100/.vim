#!/usr/bin/env bash
# Shared helpers. Finds the workspace root by walking up from cwd; no machine paths.
set -euo pipefail

SKILL_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REX="${REX_BIN_DIR:+$REX_BIN_DIR/}rex"
STATE_DIR_NAME=".ticket-desk"

find_root() {
  local d="${TICKET_DESK_ROOT:-$PWD}"
  d="$(cd "$d" && pwd)"
  while true; do
    if [[ -f "$d/$STATE_DIR_NAME/config" || -f "$d/$STATE_DIR_NAME/bookkeeping.md" ]]; then
      printf '%s' "$d"
      return 0
    fi
    [[ "$d" == "/" ]] && return 1
    d="$(dirname "$d")"
  done
}

ROOT="$(find_root || true)"
if [[ -z "$ROOT" ]]; then
  echo "error: no .ticket-desk workspace here; run $SKILL_DIR/scripts/setup-workspace.sh" >&2
  exit 1
fi
STATE_DIR="$ROOT/$STATE_DIR_NAME"

MAIN_DIR="main"
INSTALL_SCRIPT="install.sh"
JIRA_BASE_URL="https://latticeflow-ai.atlassian.net/browse"
if [[ -f "$STATE_DIR/config" ]]; then
  # shellcheck disable=SC1091
  source "$STATE_DIR/config"
fi
MAIN="$ROOT/$MAIN_DIR"

current_session() {
  local sid=""
  if [[ -n "${REX_BLOCK:-}" ]]; then
    sid="$("$REX" block inspect "$REX_BLOCK" --json 2>/dev/null | jq -r '.session_id // empty' || true)"
  fi
  if [[ -z "$sid" ]]; then
    sid="$("$REX" ls --json 2>/dev/null | jq -r '.sessions[0].session_id // empty' || true)"
  fi
  printf '%s' "$sid"
}

show_window() { # session_id window_id
  local sid="$1" wid="$2" cid=""
  cid="$("$REX" client ls --json 2>/dev/null | jq -r --arg s "$sid" \
    '[.clients[] | select((.info.kind // "") == "app") | select((.session_ids // []) | index($s))][0].client_id // empty' || true)"
  if [[ -n "$cid" ]]; then
    "$REX" -C "$cid" do session.select session_id="$sid" window_id="$wid" >/dev/null 2>&1 || true
  fi
}

window_by_label() { # session_id label
  local sid="$1" label="$2"
  "$REX" window ls -s "$sid" --json 2>/dev/null | jq -r --arg l "$label" \
    '.windows[] | select(.label == $l) | .window_id' | head -n1 || true
}
