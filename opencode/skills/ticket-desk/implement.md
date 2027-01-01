# Implementing a ticket (worktree agent)

Loaded when the user says "go" after scoping. Worktree cwd is a direct child of the workspace root; the skill and scripts live in `~/.vim/opencode/skills/ticket-desk/` (workspace state is in `<workspace>/.ticket-desk/`).

1. Read the repo's `AGENTS.md` files for the code you touch and any matching project skill.
2. You are working on one Jira work item key (a subtask or a standalone ticket). If that key is a Jira Sub-task, scope only the subtask; the parent and sibling subtasks are context, not part of this PR. PR title and updates use this work item's key.
3. Implement and test. Do not push until the user says the change is ready (or explicitly asks for the PR).
4. Before pushing, count the total diff against master:
   ```bash
   git diff --numstat origin/master | awk '$3 !~ /(^|\/)(package-lock\.json|bun\.lock|yarn\.lock|poetry\.lock|uv\.lock)$/ {a+=$1; d+=$2} END {print a+d}'
   ```
   If the total is over 500 lines, reorganize the work into ordered, reviewable commits before pushing — one logical step per commit, each with a message saying what and why.
5. Push and open a **ready** PR with `gh` (no `--draft`):
   - Title: `<type>: <summary> (PE-123)`, where `<type>` is one of `feat`, `fix`, `docs`, `test`, `ci`, `refactor`, `perf`, `chore`, `revert`. No scope. Example: `feat: add assessment export button (PE-123)`.
   - Body: plain, simple, coherent language — like one person explaining the change to another. No jargon. Include a "How to review" section: the order to read the commits and what to check in each.
   - Write the body to a temp file outside the repo (e.g. `/tmp/pr-body.md`) and use `gh pr create --base master --body-file ...`.
6. Ready for review, sync, and Jira transitions follow `~/.vim/opencode/skills/ticket-desk/SKILL.md` ("Ready for review" and "Sync and transitions"). Use `python3 ~/.vim/opencode/skills/ticket-desk/scripts/board.py ...` for board updates.
7. After merge, only apply a Jira transition the user asks for, then sync the board. Never delete the worktree or `.venv`.
