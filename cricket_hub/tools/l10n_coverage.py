#!/usr/bin/env python3
"""How much of the UI is actually localized — measured, not guessed.

Phase 4 asks for Hindi + Tamil. The infrastructure (ARB files, delegates,
language picker) landed this round, but the app has ~80 screens and 3000 string
literals; migrating them is a sprint of its own. This script turns "we're
partly done" into a number the team can move every week.

    python3 tools/l10n_coverage.py            # summary
    python3 tools/l10n_coverage.py --files    # per-file table, worst first
    python3 tools/l10n_coverage.py --gate     # exit 1 if a migrated file regresses

A file counts as **migrated** when it imports AppLocalizations. Inside a
migrated file we still look for leftover English literals, because "imported
the delegate" and "translated the screen" are different things.
"""
from __future__ import annotations

import argparse
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
LIB = ROOT / "lib"
GENERATED = "lib/l10n/generated"

# Widget arguments that take user-facing text. Matching the constructor rather
# than every string keeps `key: 'value'`, asset paths and route names out of the
# count — those are not translatable.
TEXT_CONTEXT = re.compile(
    r"""(?:
        Text\(\s*
      | (?:label|labelText|hintText|helperText|tooltip|title|subtitle|
           content|semanticLabel|errorText|prefixText|suffixText)\s*:\s*
    )['"]([^'"\n]{2,})['"]""",
    re.VERBOSE,
)

# Things that look like text but must not be translated.
SKIP_VALUES = re.compile(
    r"""^(?:
        \s*$ | https?:// | assets/ | / | [a-z0-9_.\-/]+\.(?:png|jpg|jpeg|svg|json)
      | [A-Z_]{2,}$            # SCREAMING constants
      | \d+(?:\.\d+)?$         # pure numbers
    )""",
    re.VERBOSE,
)


# Strings that are correct in every language: the brand, and the strip of
# language names shown on the picker (each name is written in its own script).
ALLOWLIST = {"CricketHub", "English · हिन्दी · தமிழ்"}

# Files that stay in English on purpose, with the reason. The gate prints these
# on every run, so an exemption can never quietly become a hiding place.
EXEMPT = {
    "lib/screens/bootstrap_error_screen.dart":
        "boot-failure diagnostics: it must render before AppLocalizations is "
        "safe to use (see bootstrap_error_screen_test.dart)",
}



def has_words(literal: str) -> bool:
    """True when the literal has English text outside its `${…}` holes.

    `'${d.day}/${d.month}'` renders two numbers — nothing to translate. Keeping
    those in the count would make the gate cry wolf and hide the real work.
    """
    depth, stripped = 0, []
    for i, ch in enumerate(literal):
        if ch == '$' and i + 1 < len(literal) and literal[i + 1] == '{':
            depth += 1
            continue
        if depth:
            if ch == '{':
                depth += 1
            elif ch == '}':
                depth -= 1
            continue
        stripped.append(ch)
    # `$runs/$wickets` is a bare value too — drop the shorthand interpolations.
    return bool(re.search(r"[A-Za-z]{2,}", re.sub(r"\$[A-Za-z_]\w*", "", "".join(stripped))))


# --------------------------------------------------------------------------
# --strict: the same question, asked about *every* literal inside Text(...),
# not only a literal that is the first thing after the paren.
#
# Why this exists: the original pattern only matched `Text('…')` and
# `label: '…'`. A ternary — `Text(busy ? 'Saving…' : 'Save')` — slipped
# through, and so did a validator returning `? 'Enter your name' : null`.
# That blind spot hid real English on the umpire onboarding screen until a
# device showed a blank page. `--strict` closes it without changing what
# `--gate` (and its exit code) means, until the backlog below is cleared.
# --------------------------------------------------------------------------

def _match_paren(src: str, open_idx: int) -> int:
    depth, i = 0, open_idx
    quote: str | None = None
    while i < len(src):
        c = src[i]
        if quote:
            if c == "\\":
                i += 2
                continue
            if c == quote:
                quote = None
        elif c in "'\"":
            quote = c
        elif c == "(":
            depth += 1
        elif c == ")":
            depth -= 1
            if depth == 0:
                return i
        i += 1
    return -1


def text_call_literals(source: str) -> list[str]:
    """Every translatable literal inside a `Text(...)` call."""
    found: list[str] = []
    for m in re.finditer(r"\bText\(", source):
        end = _match_paren(source, m.end() - 1)
        if end < 0:
            continue
        for lm in re.finditer(r"'([^'\n]{2,})'", source[m.end():end]):
            value = lm.group(1)
            if SKIP_VALUES.match(value) or value in ALLOWLIST or not has_words(value):
                continue
            found.append(value)
    return found


def scan(strict: bool = False) -> list[dict]:
    rows = []
    for path in sorted(LIB.rglob("*.dart")):
        rel = path.relative_to(ROOT).as_posix()
        if GENERATED in rel:
            continue
        source = path.read_text(encoding="utf-8")
        if rel in EXEMPT:
            continue
        literals = [
            value
            for value in TEXT_CONTEXT.findall(source)
            if not SKIP_VALUES.match(value)
            # "$count", "${line.runs}" — runtime values, nothing to translate.
            and has_words(value)
            and value not in ALLOWLIST
        ]
        extras: list[str] = []
        if strict:
            from collections import Counter

            have = Counter(literals)
            for value in text_call_literals(source):
                if have[value] > 0:
                    have[value] -= 1  # already counted by the strict pattern
                else:
                    extras.append(value)
        migrated = "AppLocalizations" in source
        rows.append(
            {
                "path": rel,
                "literals": literals,
                "extras": extras,
                "migrated": migrated,
                "lines": source.count("\n") + 1,
            }
        )
    return rows


def main() -> int:
    parser = argparse.ArgumentParser(description="l10n coverage report")
    parser.add_argument("--files", action="store_true", help="per-file table")
    parser.add_argument(
        "--strict",
        action="store_true",
        help="also count literals hidden inside Text(...) ternaries",
    )
    parser.add_argument(
        "--gate",
        action="store_true",
        help="exit 1 if a migrated file still has English literals",
    )
    args = parser.parse_args()

    rows = scan(strict=args.strict)
    total_literals = sum(len(r["literals"]) for r in rows)
    migrated = [r for r in rows if r["migrated"]]
    migrated_clean = [r for r in migrated if not r["literals"]]
    leftover_in_migrated = sum(len(r["literals"]) for r in migrated)

    print("CricketHub — localization coverage\n")
    print(f"  dart files            : {len(rows)}")
    print(f"  files importing l10n  : {len(migrated)}")
    print(f"  fully clean files     : {len(migrated_clean)}")
    print(f"  text literals total   : {total_literals}")
    print(f"  literals still in migrated files : {leftover_in_migrated}")

    if total_literals:
        localized_share = 100 * (1 - total_literals / total_literals)
        print(f"\n  (raw share is only meaningful once files are migrated; "
              f"{localized_share:.0f}% is the floor, not the answer)")

    if EXEMPT:
        print("\n  Deliberately English (exempt, with reason):")
        for rel, reason in EXEMPT.items():
            print(f"    {rel}\n      {reason}")

    print("\n  Localized verticals this round:")
    for row in migrated:
        mark = "clean" if not row["literals"] else f"{len(row['literals'])} left"
        print(f"    {row['path']:<62} {mark}")

    if args.strict:
        extra_rows = [r for r in rows if r["extras"]]
        extra_total = sum(len(r["extras"]) for r in extra_rows)
        print(f"\n  STRICT — literals inside Text(...) that the normal scan "
              f"cannot see:\n    files affected : {len(extra_rows)}"
              f"\n    literals       : {extra_total}")
        for row in sorted(extra_rows, key=lambda r: -len(r["extras"]))[:25]:
            sample = ", ".join(f'"{v}"' for v in row["extras"][:3])
            print(f"    {len(row['extras']):>4}  {row['path']}  ({sample})")

    if args.files:
        print("\n  Worst offenders (by remaining text literals):")
        for row in sorted(rows, key=lambda r: -len(r["literals"]))[:20]:
            if not row["literals"]:
                continue
            print(f"    {len(row['literals']):>4}  {row['path']}")

    if args.gate:
        regressions = [r for r in migrated if r["literals"]]
        if regressions:
            print("\nGATE FAILED — these migrated files still contain literals:")
            for row in regressions:
                print(f"  {row['path']}")
                for value in row["literals"][:5]:
                    print(f"      \"{value}\"")
            return 1
        print("\nGATE PASSED — every migrated file is clean.")

    return 0


if __name__ == "__main__":
    sys.exit(main())
