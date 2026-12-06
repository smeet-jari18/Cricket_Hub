#!/usr/bin/env python3
"""Find buttons that will blow up when placed directly inside a Row.

Why this exists
---------------
`AppTheme` gives ElevatedButton and OutlinedButton

    minimumSize: Size.fromHeight(52)   // == Size(infinity, 52)

so a button stretches to the full width it is given. That is exactly what we
want in a Column / ListView. Inside a Row the *width is unbounded*, so the
button asks for `infinity` and Flutter aborts layout with

    BoxConstraints forces an infinite width.

The frame paints nothing — on a phone that is a blank/white screen with no
error text (release builds show nothing at all). It only shows up on screens
tall enough for the row to be built, which is why a 800x600 widget test and a
quick look on an emulator can both miss it.

Fix at the call site: wrap the button in Expanded / Flexible, or give it a
bounded SizedBox(width:). Do NOT "fix" it by changing the theme — every
full-width button in the app depends on that minimumSize.

Usage
-----
    python3 tools/check_button_rows.py            # scan lib/
    python3 tools/check_button_rows.py --fix-hint  # show the suggested edit

Exit codes
    0  clean
    1  at least one button sits directly in a Row
    2  bad usage (path not found)
"""

from __future__ import annotations

import sys
from pathlib import Path

BUTTONS = ("ElevatedButton", "OutlinedButton", "FilledButton", "TextButton")
ROW_NAMES = ("Row(", "Row (")
THEME = Path("lib/core/app_theme.dart")


def risky_buttons() -> set[str]:
    """Only the buttons whose theme asks for infinite width can crash.

    A TextButton keeps Flutter's default `Size(64, 40)`, so a TextButton in a
    Row is harmless. This is read from the theme so that changing
    `minimumSize: Size.fromHeight(…)` to a bounded width automatically clears
    the warning for that button.
    """
    risky = set(BUTTONS)
    if not THEME.exists():
        return risky
    src = THEME.read_text(encoding="utf-8")
    risky = set()
    for widget, marker in (
        ("ElevatedButton", "elevatedButtonTheme"),
        ("OutlinedButton", "outlinedButtonTheme"),
        ("TextButton", "textButtonTheme"),
        ("FilledButton", "filledButtonTheme"),
    ):
        start = src.find(marker)
        if start < 0:
            continue
        close = _match_bracket(src, src.find("(", start))
        block = src[start : close if close > 0 else start + 400]
        if "Size.fromHeight" in block or "double.infinity" in block:
            risky.add(widget)
    return risky


def _match_bracket(src: str, open_idx: int) -> int:
    """Index of the closer matching the bracket at open_idx (strings/comments aware)."""
    pairs = {"(": ")", "[": "]", "{": "}"}
    stack: list[str] = []
    i = open_idx
    n = len(src)
    in_str: str | None = None
    while i < n:
        c = src[i]
        if in_str:
            if c == "\\":
                i += 2
                continue
            if c == in_str:
                in_str = None
        elif c in "'\"":
            if src.startswith(c * 3, i):
                end = src.find(c * 3, i + 3)
                i = n if end < 0 else end + 3
                continue
            in_str = c
        elif c == "/" and i + 1 < n and src[i + 1] == "/":
            nl = src.find("\n", i)
            i = n if nl < 0 else nl
            continue
        elif c in pairs:
            stack.append(pairs[c])
        elif stack and c == stack[-1]:
            stack.pop()
            if not stack:
                return i
        i += 1
    return -1


def _top_level_items(block: str, open_idx: int, close_idx: int) -> list[str]:
    """Split the text between [ and ] into top-level, comma-separated items."""
    items: list[str] = []
    start = open_idx + 1
    depth = 0
    in_str: str | None = None
    i = start
    while i < close_idx:
        c = block[i]
        if in_str:
            if c == "\\":
                i += 2
                continue
            if c == in_str:
                in_str = None
        elif c in "'\"":
            in_str = c
        elif c in "([{":
            depth += 1
        elif c in ")]}":
            depth -= 1
        elif c == "," and depth == 0:
            items.append(block[start:i])
            start = i + 1
        i += 1
    tail = block[start:close_idx]
    if tail.strip():
        items.append(tail)
    return [s.strip() for s in items if s.strip()]


def scan_file(path: Path) -> list[tuple[int, str]]:
    src = path.read_text(encoding="utf-8")
    problems: list[tuple[int, str]] = []

    for name in ROW_NAMES:
        pos = 0
        while True:
            idx = src.find(name, pos)
            if idx < 0:
                break
            pos = idx + len(name)
            # Skip `Row(` inside comments/strings by a cheap guard: the line
            # must not start with // once trimmed.
            line_start = src.rfind("\n", 0, idx) + 1
            if src[line_start:idx].strip().startswith("//"):
                continue
            open_paren = src.index("(", idx)
            close_paren = _match_bracket(src, open_paren)
            if close_paren < 0:
                continue
            body = src[open_paren:close_paren]
            children_at = body.find("children:")
            if children_at < 0:
                continue
            bracket = body.find("[", children_at)
            if bracket < 0:
                continue
            bracket_close = _match_bracket(body, bracket)
            if bracket_close < 0:
                continue
            for item in _top_level_items(body, bracket, bracket_close):
                head = item.lstrip()
                while head.startswith("if(") or head.startswith("if ("):
                    # `if (cond) Expanded(...)` — look past the condition.
                    close = _match_bracket(head, head.find("("))
                    if close < 0:
                        break
                    head = head[close + 1 :].lstrip()
                bare = next((b for b in BUTTONS if head.startswith(b)), None)
                if bare is None:
                    continue
                line = src.count("\n", 0, idx) + 1
                snippet = " ".join(item.split())[:70]
                problems.append((line, f"{bare} directly in Row -> {snippet}"))
    return problems


def main(argv: list[str]) -> int:
    root = Path(argv[1]) if len(argv) > 1 and not argv[1].startswith("-") else Path("lib")
    if not root.exists():
        print(f"path not found: {root}", file=sys.stderr)
        return 2

    global BUTTONS
    risky = risky_buttons()
    BUTTONS = tuple(b for b in BUTTONS if b in risky)
    if not BUTTONS:
        print("OK — no theme gives a button an infinite minimum width.")
        return 0

    files = sorted(root.rglob("*.dart")) if root.is_dir() else [root]
    total = 0
    for f in files:
        for line, msg in scan_file(f):
            print(f"{f}:{line}  {msg}")
            total += 1

    if total:
        print(
            f"\n{total} button(s) sit directly in a Row — each one is a "
            "blank-screen crash on a tall device.\n"
            "Wrap in Expanded(...) (or Flexible / SizedBox(width:)) — "
            "do not change the theme."
        )
        return 1
    print(f"OK — no bare button inside a Row ({len(files)} files scanned).")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
