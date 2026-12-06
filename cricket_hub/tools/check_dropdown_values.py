#!/usr/bin/env python3
"""Find dropdowns whose value is a model object instead of an id.

Why this exists
---------------
Flutter's DropdownButton asserts that exactly one menu item matches its value.
Models in this project (`Team`, `Ground`, `Umpire`, …) are plain classes with no
`==`, so *two reads of the same document are different objects*. Any screen that
stores the selected object in state and rebuilds from a stream eventually hits

    There should be exactly one item with [DropdownButton]'s value:
    Instance of 'Team'.

...which lands the user on a red/grey error page. Strings and numbers compare by
value, so holding an **id** makes the whole class of bug impossible.

What counts as a violation
--------------------------
    DropdownButton<Team>(               # generic is not a primitive
    DropdownButtonFormField<Ground>(    # idem

Primitives allowed: String, int, double, num, bool, and their nullable forms.
Enums are fine (they are canonical instances), so `DropdownButton<Foo?>` where
Foo is declared `enum` in lib/ is accepted.

Usage
-----
    python3 tools/check_dropdown_values.py [lib]

Exit codes
    0  clean
    1  at least one dropdown is valued by a non-primitive type
    2  bad usage (path not found)
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

PRIMITIVES = {
    "String",
    "int",
    "double",
    "num",
    "bool",
    "Object",
    "dynamic",
    "Duration",
}

ENUM_DECL = re.compile(r"\benum\s+([A-Za-z_]\w*)")
DROPDOWN = re.compile(r"\b(DropdownButton|DropdownButtonFormField)\s*<\s*([^>]+?)\s*>")


def declared_enums(root: Path) -> set[str]:
    names: set[str] = set()
    for path in root.rglob("*.dart"):
        names.update(ENUM_DECL.findall(path.read_text(encoding="utf-8")))
    return names


def main(argv: list[str]) -> int:
    root = Path(argv[1]) if len(argv) > 1 else Path("lib")
    if not root.exists():
        print(f"path not found: {root}", file=sys.stderr)
        return 2

    enums = declared_enums(root)
    problems: list[tuple[Path, int, str, str]] = []

    for path in sorted(root.rglob("*.dart")):
        if "l10n/generated" in path.as_posix():
            continue
        for line_no, line in enumerate(
            path.read_text(encoding="utf-8").splitlines(), start=1
        ):
            stripped = line.lstrip()
            if stripped.startswith("//"):
                continue
            for widget, arg in DROPDOWN.findall(line):
                base = arg.replace("?", "").strip()
                if base in PRIMITIVES or base in enums:
                    continue
                problems.append((path, line_no, widget, arg.strip()))

    for path, line_no, widget, arg in problems:
        print(f"{path}:{line_no}  {widget}<{arg}>  -> hold an id, not the model")
    if problems:
        print(
            f"\n{len(problems)} dropdown(s) are keyed by a model object. Models have "
            "no ==, so a stream re-emit invalidates the selection and Flutter "
            "asserts. Use the id (String) and resolve the model per frame — see "
            "lib/widgets/team_dropdown.dart."
        )
        return 1

    print(f"OK — every dropdown is keyed by a primitive or enum ({len(enums)} enums known).")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
