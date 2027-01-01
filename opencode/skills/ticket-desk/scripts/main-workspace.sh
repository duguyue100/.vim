#!/usr/bin/env bash
# Open the main workspace tab: left nvim on bookkeeping.md, right opencode delegator.
# Rebuilds the Main tab so nvim always targets the delegator session from OPENCODE_SESSION.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

BOARD="$ROOT/.ticket-desk/bookkeeping.md"
STATE_FILE="$ROOT/.ticket-desk/main-opencode-session"
python3 "$SKILL_DIR/scripts/board.py" init

SID="$(current_session)"

main_session_id() {
  local sid=""
  if [[ -f "$STATE_FILE" ]]; then
    sid="$(cat "$STATE_FILE")"
    if opencode api get /api/session --param directory="$ROOT" --param order=desc --param parentID=null 2>/dev/null \
      | jq -e --arg id "$sid" '.data | map(.id) | index($id) != null' >/dev/null; then
      printf '%s' "$sid"
      return
    fi
  fi
  local payload
  payload="$(jq -n --arg d "$ROOT" '{location: {directory: $d}}')"
  sid="$(opencode api post /api/session --data "$payload" | jq -r '.data.id // empty')"
  [[ -n "$sid" ]] || return 1
  printf '%s' "$sid" >"$STATE_FILE"
  printf '%s' "$sid"
}

SID_OC="$(main_session_id)"
if [[ -z "$SID_OC" ]]; then
  echo "error: failed to create opencode session for $ROOT" >&2
  exit 1
fi

if [[ -z "$SID" ]]; then
  CREATED="$("$REX" new main -c "$ROOT" --window Main --env OPENCODE_SESSION="$SID_OC" --json -- nvim "$BOARD")"
  SID="$(printf '%s' "$CREATED" | jq -r '.session_id')"
  WIN="$(printf '%s' "$CREATED" | jq -r '.initial_windows[0].window_id')"
  BLK="$(printf '%s' "$CREATED" | jq -r '.initial_windows[0].block_ids[0]')"
else
  WIN="$(window_by_label "$SID" "Main")"
  if [[ -n "$WIN" ]]; then
    "$REX" window close -s "$SID" "$WIN" >/dev/null
  fi
  CREATED="$("$REX" window new Main -s "$SID" -c "$ROOT" --env OPENCODE_SESSION="$SID_OC" --json -- nvim "$BOARD")"
  WIN="$(printf '%s' "$CREATED" | jq -r '.window_id')"
  BLK="$(printf '%s' "$CREATED" | jq -r '.block_ids[0]')"
fi

"$REX" split -s "$SID" -b "$BLK" --split=right --ratio 50 \
  --label opencode --focus=false -c "$ROOT" --json -- opencode --session "$SID_OC" >/dev/null

show_window "$SID" "$WIN"
echo "main workspace ready"
