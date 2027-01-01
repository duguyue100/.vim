#!/usr/bin/env bash
# Open a ticket tab: nvim on top (80%), opencode session below (20%).
# Usage: ticket-tab.sh <PE-key> <worktree-dir> <title> [brief-file]
# Brief is pasted into the opencode prompt; no implementation starts automatically.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

if [[ $# -lt 3 ]]; then
  echo "usage: ticket-tab.sh <PE-key> <worktree-dir> <title> [brief-file]" >&2
  exit 1
fi
KEY="$1"
DIR="$(cd "$2" && pwd)"
TITLE="$3"
BRIEF_FILE="${4:-}"
JIRA_BASE="${JIRA_BASE_URL:-https://latticeflow-ai.atlassian.net/browse}"

SID_REX="$(current_session)"
if [[ -z "$SID_REX" ]]; then
  echo "error: no Rex session found; run main-workspace.sh first" >&2
  exit 1
fi

EXISTING="$(window_by_label "$SID_REX" "$KEY")"
if [[ -n "$EXISTING" ]]; then
  show_window "$SID_REX" "$EXISTING"
  echo "existing tab $KEY"
  exit 0
fi

# Create the opencode session first so nvim can target it with <leader>oa.
SESSION_JSON="$(jq -n --arg d "$DIR" '{location: {directory: $d}}')"
SID_OC="$(opencode api post /api/session --data "$SESSION_JSON" | jq -r '.data.id // empty')"
if [[ -z "$SID_OC" ]]; then
  echo "error: failed to create opencode session for $DIR" >&2
  exit 1
fi

PROMPT="You're in the worktree for $KEY: $TITLE
Jira: $JIRA_BASE/$KEY"
if [[ -n "$BRIEF_FILE" && -f "$BRIEF_FILE" ]]; then
  PROMPT+=$'\nBrief:\n'"$(cat "$BRIEF_FILE")"
fi
PROMPT+=$'\n\nDo not implement yet — we will scope first. When I say go, read\n'"$SKILL_DIR/implement.md"$'\nand follow it for commits and the PR.'

PROMPT_DATA="$(jq -n --arg t "$PROMPT" '{text: $t}')"
opencode api post "/api/session/$SID_OC/prompt" --data "$PROMPT_DATA" >/dev/null

CREATED="$("$REX" window new "$KEY" -c "$DIR" --env OPENCODE_SESSION="$SID_OC" --json -- nvim)"
WIN_ID="$(printf '%s' "$CREATED" | jq -r '.window_id')"
NVIM_BLOCK="$(printf '%s' "$CREATED" | jq -r '.block_ids[0]')"
SESSION_ID="$(printf '%s' "$CREATED" | jq -r '.session_id')"

"$REX" split -s "$SESSION_ID" -b "$NVIM_BLOCK" --split=below --ratio 20 \
  --label opencode --focus=false -c "$DIR" --json -- opencode --session "$SID_OC" >/dev/null

show_window "$SESSION_ID" "$WIN_ID"
echo "opened tab $KEY in $DIR"
