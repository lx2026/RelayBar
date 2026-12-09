#!/usr/bin/env python3
"""Report the source inventory and test wiring documented in the UX parity ledger."""

import re
import sys
from pathlib import Path

LEDGER = Path(__file__).resolve().parents[1] / "docs/system-specs/shared/ux-parity.md"


def selected_cases(source, loop):
    """Read the quoted case names in the test's literal Swift array."""
    match = re.search(re.escape(loop) + r"\s*\[([^\]]*)\]", source)
    if not match:
        print(f"Fixture loop missing: {loop}", file=sys.stderr)
        return set()
    return set(re.findall(r'"([^"]+)"', match[1]))


def enum_cases(source, name):
    declaration = re.search(r"enum " + name + r"[^{}]*\{\s*((?:case [^\n]+\s*)+)", source)
    if not declaration:
        return set()
    return {alias or identifier for identifier, alias in
            re.findall(r'(\w+)(?:\s*=\s*"([^"]+)")?', declaration[1].replace("case ", ""))}


COLUMNS = ["Behaviour", "RelayBar", "Mobile", "Where decided", "Status", "Direction"]


def behaviour_rows(ledger):
    """Return the behaviour rows and the lines whose shape is not the ledger's: one column per app, RelayBar and mobile."""
    rows, malformed, inside = [], [], False
    for line in ledger.splitlines():
        if not line.startswith("|"):
            inside = False
            continue
        cells = [cell.strip() for cell in line.strip().strip("|").split("|")]
        if cells[0] == "Behaviour":
            inside = True
            if cells != COLUMNS:
                malformed.append(line)
        elif inside and not set(line) <= set("|-: "):
            if len(cells) == len(COLUMNS):
                rows.append(dict(zip(COLUMNS, cells)))
            else:
                malformed.append(line)
    return rows, malformed


def active_tasks(direction, base, specs):
    """The numbered task spec files a direction links that exist directly in `specs`, the active task specs."""
    found = []
    for link in re.findall(r"\]\(([^)\s]+\.md)\)", direction):
        path = (base / link).resolve()
        if path.is_file() and path.parent == specs and re.fullmatch(r"\d{3}-.+\.md", path.name):
            found.append(path.name)
    return found


def main(ledger_path=LEDGER):
    ledger = ledger_path.read_text()
    sources = {}
    paths = {}
    missing = False
    for label, relative in re.findall(r"^\[([^\]]+)\]: (.+)$", ledger, re.MULTILINE):
        path = ledger_path.parent / relative
        paths[label] = path
        if path.is_file():
            sources[label] = path.read_text()
        else:
            print(f"Missing ledger file: {relative}", file=sys.stderr)
            sources[label] = ""
            missing = True

    rows, malformed = behaviour_rows(ledger)
    for line in malformed:
        print(f"Ledger row not in the shape {' | '.join(COLUMNS)}: {line}", file=sys.stderr)
    # A row may rest at "To fix" while its direction links the spec of an active task that closes it: a numbered spec
    # file directly in docs/task-specs/, not one in the archive and not a task merely named in the text. Such a row is
    # owed, not outstanding.
    specs = (ledger_path.resolve().parents[2] / "task-specs").resolve()

    def owed(row):
        return bool(active_tasks(row["Direction"], ledger_path.parent, specs))
    fixing = [row for row in rows if row["Status"] == "To fix"]
    owed_rows = [row for row in fixing if owed(row)]
    outstanding = len(fixing) - len(owed_rows)
    definitions = 0
    for line in ledger.splitlines():
        if not line.startswith("|"):
            continue
        cells = [cell.strip() for cell in line.strip("|").split("|")]
        if cells[0] in {"Table", "Palette", "PNG", "Limit"}:
            label = cells[1].strip("[]")
            for excerpt in re.findall(r"`([^`]+)`", cells[2]):
                if excerpt in sources[label]:
                    definitions += 1
                else:
                    print(f"Missing definition in {label}: {excerpt}", file=sys.stderr)

    groups = re.findall(r'\.init\(\s*name:\s*"([^"]+)"', sources["Grouping fixtures"])
    wired = ("in CompanionGroupingFixture.all" in sources["Mac grouping test"]
             and "arguments: CompanionGroupingFixture.all" in sources["Mobile grouping test"])
    pages = {p.stem for p in paths["ordinary"].parent.glob("*.html")}
    mac = selected_cases(sources["Mac Markdown test"], "for (name, source) in")
    mobile = selected_cases(sources["Mobile Markdown test"], "for name in")
    covered = (len(groups) if wired else 0) + len(pages & mac & mobile)
    total = len(groups) + len(pages)
    browsing = sources["Browsing fixtures"]
    browsing_tests = (sources["Mac browsing test"], sources["Mobile grouping test"])
    fixtures_dir = paths["Browsing fixtures"].parent
    pngs = {p.stem for p in (fixtures_dir / "PNG").glob("*.png")}
    named_pngs = enum_cases(browsing, "PNGFixture")
    browsing_cases = enum_cases(browsing, "BrowsingFixture")
    connections = re.findall(r"^  \(\.\w+,", browsing, re.M)
    for loop, available, expected in [
        ("BrowsingFixture.allCases", len(browsing_cases), len(browsing_cases)),
        ("PNGFixture.allCases", len(pngs & named_pngs), len(pngs | named_pngs)),
        ("connectionFixtures", len(connections), len(connections)),
    ]:
        total += expected
        if all(f"for sample in {loop}" in test for test in browsing_tests):
            covered += available
    search_cases = enum_cases(sources["Search fixtures"], "SearchRuleFixture")
    total += len(search_cases)
    if all("for sample in SearchRuleFixture.allCases" in sources[label] for label in ("Mac search test", "Mobile search test")):
        covered += len(search_cases)
    quick_cases = sources["Search fixtures"].split("public enum QuickOpenFixture", 1)[1]
    count = len(re.findall(r'^    \("', quick_cases, re.M))
    total += count
    if all("for sample in QuickOpenFixture.cases" in sources[label] for label in ("Mac search test", "Mobile search test")):
        covered += count
    fixtures = f"{covered}/{total}"
    print(f"Definitions outside AppComposition: {definitions}")
    print(f"Shared fixture cases covered: {fixtures}")
    print(f"Ledger rows: {len(rows)}")
    print(f"Ledger rows to fix: {outstanding}")
    for row in owed_rows:
        print(f"Owed by an active task: {row['Behaviour']}")
    print(f"Total: {definitions} definitions, {fixtures} fixture cases, {outstanding} rows to fix")
    return int(missing or bool(malformed) or not rows)


if __name__ == "__main__":
    sys.exit(main())
