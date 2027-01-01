#!/usr/bin/env python3
"""Update .ticket-desk/bookkeeping.md atomically: parent blocks with nested subtasks."""
from __future__ import annotations

import argparse
import fcntl
import os
import re
import sys
import tempfile
from pathlib import Path

STATE_DIR = ".ticket-desk"
DONE = {"DONE", "CLOSED"}
KEY_RE = re.compile(r"^PE-\d+$")
HEAD_RE = re.compile(r"^##\s+(PE-\d+)\s+(.*)$")
CHILD_RE = re.compile(r"^\s+-\s+(PE-\d+)\s+(.*)$")


def parse_fields(rest: str) -> tuple[str, str, str]:
    parts = rest.split(" · ")
    title = parts[0].strip()
    status = parts[1].strip() if len(parts) > 1 else ""
    note = " · ".join(parts[2:]).strip() if len(parts) > 2 else ""
    return title, status, note


def parse(path: Path) -> list[dict]:
    blocks: list[dict] = []
    if not path.exists():
        return blocks
    for raw in path.read_text().splitlines():
        head = HEAD_RE.match(raw)
        if head:
            title, status, note = parse_fields(head.group(2))
            note = " · ".join(p for p in note.split(" · ") if p and not re.match(r"^sub \d+/\d+$", p))
            blocks.append(
                {"key": head.group(1), "title": title, "status": status, "note": note, "children": []}
            )
            continue
        child = CHILD_RE.match(raw)
        if child and blocks:
            title, status, note = parse_fields(child.group(2))
            blocks[-1]["children"].append(
                {"key": child.group(1), "title": title, "status": status, "note": note}
            )
    return blocks


def line_for(key: str, item: dict) -> str:
    parts = [item["key"], item["title"], item["status"]]
    text = f"{parts[0]} {parts[1]}".rstrip()
    if parts[2]:
        text += f" · {parts[2]}"
    if item.get("note"):
        text += f" · {item['note']}"
    return text


def render(blocks: list[dict]) -> str:
    out = ["# Bookkeeping", ""]
    for b in blocks:
        heading = line_for(b["key"], b)
        if b["children"]:
            done = sum(1 for c in b["children"] if c["status"].upper() in DONE)
            heading += f" · sub {done}/{len(b['children'])}"
        out.append("## " + heading)
        for c in b["children"]:
            out.append("  - " + line_for(c["key"], c))
        out.append("")
    return "\n".join(out).rstrip() + "\n"


def locked_update(path: Path, mutate) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    lock_path = path.with_suffix(path.suffix + ".lock")
    with open(lock_path, "w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        blocks = parse(path)
        mutate(blocks)
        fd, tmp = tempfile.mkstemp(dir=path.parent, prefix=".bookkeeping.", suffix=".tmp")
        try:
            with os.fdopen(fd, "w") as f:
                f.write(render(blocks))
            os.replace(tmp, path)
            os.chmod(path, 0o644)
        finally:
            if os.path.exists(tmp):
                os.unlink(tmp)


def find_block(blocks: list[dict], key: str):
    for b in blocks:
        if b["key"] == key:
            return b
        for c in b["children"]:
            if c["key"] == key:
                return ("child", b, c)
    return None


def cmd_set(args, path: Path) -> int:
    if not KEY_RE.match(args.key):
        print(f"error: ticket key must look like PE-123, got {args.key!r}", file=sys.stderr)
        return 1

    def apply(target: dict, default_status: str | None = None) -> None:
        if args.title is not None:
            target["title"] = args.title
        if args.status is not None:
            target["status"] = args.status
        elif default_status is not None:
            target["status"] = default_status
        if args.note is not None:
            target["note"] = args.note

    def mutate(blocks: list[dict]) -> None:
        if args.parent:
            if not KEY_RE.match(args.parent):
                raise SystemExit(f"error: bad parent key {args.parent!r}")
            found = find_block(blocks, args.key)
            parent = next((b for b in blocks if b["key"] == args.parent), None)
            if parent is None:
                raise SystemExit(f"error: parent {args.parent} is not on the board; set it first")
            if isinstance(found, tuple):
                if found[1]["key"] != args.parent:
                    raise SystemExit(f"error: {args.key} already belongs to {found[1]['key']}")
                apply(found[2], "TO DO")
                return
            if found is not None:
                raise SystemExit(f"error: {args.key} is a top-level row, not a subtask")
            if not args.title:
                raise SystemExit(f"error: {args.key} is not on the board; pass --title")
            parent["children"].append(
                {
                    "key": args.key,
                    "title": args.title,
                    "status": args.status or "TO DO",
                    "note": args.note or "",
                }
            )
            return
        found = find_block(blocks, args.key)
        if isinstance(found, tuple):
            apply(found[2])
            return
        if found is None:
            if not args.title:
                raise SystemExit(f"error: {args.key} is not on the board; pass --title")
            blocks.append(
                {
                    "key": args.key,
                    "title": args.title,
                    "status": args.status or "TO DO",
                    "note": args.note or "",
                    "children": [],
                }
            )
            return
        apply(found)

    locked_update(path, mutate)
    return 0


def cmd_list(args, path: Path) -> int:
    for b in parse(path):
        print(f"{b['key']}\t{b['status']}\t{b['title']}\t{b['note']}\t")
        for c in b["children"]:
            print(f"{c['key']}\t{c['status']}\t{c['title']}\t{c['note']}\t{b['key']}")
    return 0


def cmd_init(args, path: Path) -> int:
    if not path.exists():
        locked_update(path, lambda blocks: None)
    return 0


def self_test() -> int:
    with tempfile.TemporaryDirectory() as td:
        path = Path(td) / "bookkeeping.md"
        locked_update(path, lambda blocks: None)
        cmd_set(argparse.Namespace(key="PE-2301", title="Add MCP tests", status="IN PROGRESS", note=None, parent=None), path)
        cmd_set(argparse.Namespace(key="PE-2302", title="Support mcp connection", status="TO DO", note="#12 @anna", parent="PE-2301"), path)
        cmd_set(argparse.Namespace(key="PE-2303", title="MCP model in snippets", status="DONE", note="", parent="PE-2301"), path)
        cmd_set(argparse.Namespace(key="PE-124", title="Theme cleanup", status="IN REVIEW", note="#456 @anna", parent=None), path)
        blocks = parse(path)
        assert [b["key"] for b in blocks] == ["PE-2301", "PE-124"]
        assert [c["key"] for c in blocks[0]["children"]] == ["PE-2302", "PE-2303"]
        assert blocks[0]["children"][1]["status"] == "DONE"
        text = path.read_text()
        assert "## PE-2301 Add MCP tests · IN PROGRESS · sub 1/2" in text, text
        assert "  - PE-2302 Support mcp connection · TO DO · #12 @anna" in text, text
        cmd_set(argparse.Namespace(key="PE-2302", title=None, status="IN REVIEW", note="#12 @anna", parent=None), path)
        b = parse(path)[0]["children"][0]
        assert b["status"] == "IN REVIEW" and b["title"] == "Support mcp connection"
        cmd_set(argparse.Namespace(key="PE-2302", title=None, status="TO DO", note="", parent=None), path)
        cmd_set(argparse.Namespace(key="PE-2303", title=None, status="DONE", note="", parent=None), path)
        blocks = parse(path)
        assert blocks[0]["children"][0]["key"] == "PE-2302"
    print("board.py self-test ok")
    return 0


def find_root() -> Path | None:
    env_root = os.environ.get("TICKET_DESK_ROOT")
    start = Path(env_root).resolve() if env_root else Path.cwd()
    for d in [start, *start.parents]:
        if (d / STATE_DIR / "config").exists() or (d / STATE_DIR / "bookkeeping.md").exists():
            return d
    return None


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--board", default=os.environ.get("TICKET_BOARD_FILE"))
    ap.add_argument("--self-test", action="store_true")
    sub = ap.add_subparsers(dest="cmd")
    p_set = sub.add_parser("set", help="add or update a ticket or subtask")
    p_set.add_argument("key")
    p_set.add_argument("--title")
    p_set.add_argument("--status")
    p_set.add_argument("--note")
    p_set.add_argument("--parent", help="place this ticket as a subtask under a parent row")
    sub.add_parser("list")
    sub.add_parser("init")
    args = ap.parse_args()
    if args.self_test:
        return self_test()
    if args.board:
        path = Path(args.board)
    else:
        root = find_root()
        if root is None:
            print(
                f"error: no .ticket-desk folder here; run {Path(__file__).parent / 'setup-workspace.sh'}",
                file=sys.stderr,
            )
            return 1
        path = root / STATE_DIR / "bookkeeping.md"
    if args.cmd == "set":
        return cmd_set(args, path)
    if args.cmd == "list":
        return cmd_list(args, path)
    if args.cmd == "init":
        return cmd_init(args, path)
    ap.print_help()
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
