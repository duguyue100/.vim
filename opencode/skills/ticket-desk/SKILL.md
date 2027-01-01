---
name: ticket-desk
description: Use when working with the ticket-desk bookkeeping board (bookkeeping.md): setting up a workspace folder for ticket-desk, starting or resuming PE-* tickets (worktree, venv, Rex tab), marking a ticket ready for review (Jira transition, story points, GitHub reviewer), tracking PR state, syncing the board, or applying a Jira status transition. Also use when the user says "setup ticket desk for me" in a folder.
---

# Ticket desk

The skill lives in the dotfiles at `~/.vim/opencode/skills/ticket-desk/` and is available to every OpenCode session. A workspace only holds state in `<workspace>/.ticket-desk/`; never copy the skill into a workspace.

Scripts: `~/.vim/opencode/skills/ticket-desk/scripts/`. They find the workspace root by walking up from the current directory looking for `.ticket-desk/`, and read `.ticket-desk/config` (`MAIN_DIR`, `INSTALL_SCRIPT`, `JIRA_BASE_URL`).

Board rules:
- `.ticket-desk/bookkeeping.md` is a cache; Jira and GitHub are the truth. Always change the source first, then update the board with `board.py`.
- Never edit `bookkeeping.md` by hand from an agent; use `python3 ~/.vim/opencode/skills/ticket-desk/scripts/board.py set ...`.
- Never delete worktrees, `.venv`, Docker containers, or root-owned files. Cleanup is the user's job; only label rows.
- Never hardcode Jira transition IDs. Call the Jira transition listing tool and pick the transition whose *resulting status* matches the target (transition name and destination status are different things).

## Setup workspace

Trigger: user is in a workspace folder and says "setup the ticket desk for me" / "set up ticket desk here".

1. Run from the workspace folder:
   ```bash
   ~/.vim/opencode/skills/ticket-desk/scripts/setup-workspace.sh
   ```
   If the repo checkout is not at `<folder>/main` or the install script is not `install.sh`, pass `--main-dir <dir>` / `--install-script <file>` / `--jira-base-url <url>`.
2. It creates `<workspace>/.ticket-desk/` with `config` and `bookkeeping.md` (keeps existing files untouched) and checks dependencies (`git`, `gh` auth, `opencode`, `rex`, `uv`, `jq`, `python3`).
3. Report warnings from the script. Do not copy the skill into the workspace.

## Start tickets

Trigger: user sends `start PE-123` or `start PE-123 PE-456` (selected lines from the board), optionally naming a branch (`start PE-2302 branch <name>` or "use branch <name>").

For each key, in order:

0. **Subtasks are separate work items; the parent is only a grouping row.**
   - If the key is a Jira Sub-task: the work item is this subtask key. Resolve its parent via Jira; ensure the parent grouping row exists on the board (`board.py set <parent> --title "Parent summary" --status "Parent status"` if missing). The subtask gets its own worktree, branch, tab, and PR. Put the parent summary/context and sibling subtask names in the brief; scope only the subtask.
   - If the key is a parent with subtasks and the user did not explicitly ask to treat the parent as its own ticket: do not create a parent worktree. Sync the parent row and each subtask as child rows (`board.py set <sub> --parent <parent> --title ... --status ...`) and tell the user which subtask lines to select.
   - Standalone ticket: normal single worktree.
1. Read the work item with the Jira tools (and the parent when it is a subtask): summary, description, acceptance criteria, current status, Story Points, Reviewer.
   - Stop this item and report if it has no checkable description/acceptance criteria (from itself or its parent context), or is DONE/CLOSED. Missing Story Points or Reviewer is fine. IN PROGRESS / IN REVIEW / IN TESTING are allowed: this may be a resume on another machine where the local worktree is gone — set it up fresh locally.
2. Create/resume worktree + environment (idempotent):
   ```bash
   ~/.vim/opencode/skills/ticket-desk/scripts/new-worktree.sh PE-2302 "Support mcp as a new connection type" [branch]
   ```
   Pass the branch as the third argument only when the user named one. The script reuses an existing local worktree for the key, attaches an existing local branch, checks out the single remote `origin/PE-2302-*` branch if present, or creates a fresh branch from `origin/master` if none exists. It prints the worktree path. If it fails, record the failure in your reply and continue with the next item.
3. Move the work item's Jira issue to `IN PROGRESS` **only if it is currently TO DO/DRAFT** (use the transitions tool; do not change its parent). If it is already IN PROGRESS or later (IN REVIEW / IN TESTING / WAITING FOR RELEASE), leave Jira status alone and report the current status. If Jira blocks the move (required screen/fields, or no direct transition), mention the failure and continue.
4. Write a brief file (description + acceptance criteria + parent/sibling context when subtask, plus note that an existing branch may contain prior work) and open the tab:
   ```bash
   ~/.vim/opencode/skills/ticket-desk/scripts/ticket-tab.sh PE-2302 "<worktree-path>" "Support mcp as a new connection type" "<brief-file>"
   ```
   The script creates the opencode session, opens nvim (80%) above opencode (20%), and primes the worktree agent with the brief and "do not implement yet". It switches the user's Rex client to the new tab.
5. Update the board with the work item's current Jira status (after step 3):
   ```bash
   python3 ~/.vim/opencode/skills/ticket-desk/scripts/board.py set PE-2302 --parent PE-2301 --title "Support mcp as a new connection type" --status "<current status>"
   ```
   For a standalone ticket omit `--parent`.

Report one line per item: key, whether the branch was created or resumed, Jira status result, tab opened, any warnings. Then stop; the worktree agent waits for the user to scope.

## Ready for review

Trigger: user is in the worktree tab and tells the worktree agent something like "ready for review, reviewer @anna" (or names a reviewer). Load this skill from `~/.vim/opencode/skills/ticket-desk/SKILL.md` if not already loaded.

1. The PR must already be open and ready (not draft) per `implement.md`. Check with `gh pr view --json number,state,isDraft,url`.
2. Resolve the reviewer name to a GitHub login. If the user says "use ticket reviewer", start from the Jira Reviewer field. Use the repo's org member list (`gh api orgs/<owner>/members --paginate --jq '.[].login'`) and match an exact, unique login or display name; if ambiguous, ask the user instead of guessing. Then:
   ```bash
   gh pr edit <number> --add-reviewer <login>
   ```
3. Read Story Points from Jira. If empty, ask the user for the number (only set what they say), then edit the issue's Story Points field.
4. Move this work item's Jira issue to `IN REVIEW` via the transitions tool (match destination status). Do not move its parent or siblings unless the user asks.
5. Update the board (a subtask keeps its `--parent`):
   ```bash
   python3 ~/.vim/opencode/skills/ticket-desk/scripts/board.py set PE-2302 --parent PE-2301 --status "IN REVIEW" --note "#<pr> @<login>"
   ```
   For a standalone ticket omit `--parent`.

## Sync and transitions

"Sync" only refreshes tickets that are already listed in `.ticket-desk/bookkeeping.md`. It is never a Jira import:
- Run `board.py list` first. If no rows are on the board, say the board is empty and stop — do not query or import Jira tickets.
- If a ticket key is named (`sync PE-123`), refresh just that row. Otherwise refresh every row currently on the board.
- Never add tickets to the board during sync.
- Only add tickets from Jira when the user explicitly asks to add/import tickets (e.g. "add my sprint tickets"): include the active sprint (for example PE Sprint 14) and backlog, assigned to the user unless they name someone else, and skip DONE/CLOSED tickets. Never include past/closed sprints (such as PE Sprint 13) or their tickets. Keep hierarchy: a parent row is a heading with its subtasks nested as child rows (`--parent`); include a parent's subtasks when the parent is included.

Trigger: "sync PE-123" / "sync board", "move PE-123 to IN TESTING", "merged", "close PE-123".

1. Read Jira state for every work item row (child rows and standalone top-level rows): status, Story Points, Reviewer, pr state via `gh pr view`. For a parent heading row, refresh the parent's Jira status; the `sub n/m` rollup is derived automatically from child statuses (done = Done/Closed), so never pass it as a note.
2. If the user named a target status, apply that Jira transition on the named issue only (match destination status). If they asked for a parent and its subtasks, apply to all of them. Otherwise do not change Jira.
3. Refresh each row with `board.py set`:
   - status = current Jira status,
   - note = compact facts only: `#<pr> @<login>`, add `merged` if the PR is merged,
   - run `~/.vim/opencode/skills/ticket-desk/scripts/cleanup-scan.sh`; if it lists the key, append `cleanup` to the note,
   - pass `--parent <parent>` for child rows.
4. Present the board with `python3 ~/.vim/opencode/skills/ticket-desk/scripts/board.py list` if the user asked to see it.
5. If the Jira transition fails because of a required field/screen, report the failure; do not force it.

## Useful commands

- Board rows: `python3 ~/.vim/opencode/skills/ticket-desk/scripts/board.py list`
- Update a row: `python3 ~/.vim/opencode/skills/ticket-desk/scripts/board.py set PE-2302 [--parent PE-2301] [--title "..."] [--status "IN REVIEW"] [--note "..."]`
- Merged worktrees (read-only): `~/.vim/opencode/skills/ticket-desk/scripts/cleanup-scan.sh`
- Reopen main workspace tab: `~/.vim/opencode/skills/ticket-desk/scripts/main-workspace.sh`
