"""Run one GitHub Actions step. Keep its log on the runner for the final summary."""
import os
from pathlib import Path
import re
import shlex
import subprocess
import sys
import time

TESTS = ("scripts", "transport", "shared", "relaybar", "mobile-package", "webkit")
COMMANDS = {
    "setup": ["bash", "scripts/select-ci-xcode.sh"],
    "compile": ["xcrun", "swift", "build", "--package-path", "Apps/RelayBar",
                "--build-tests", "-Xswiftc", "-warnings-as-errors"],
    **{name: ["./scripts/test.sh", "--stage", name] for name in TESTS},
    "release": ["xcodebuild", "-project", "Apps/RelayBar/RelayBar.xcodeproj",
                "-scheme", "RelayBar", "-configuration", "Release",
                "-destination", "platform=macOS", "CODE_SIGNING_ALLOWED=NO", "build"],
}


def run(directory, stage):
    # A start marker with no exit status identifies an interrupted step.
    (directory / f"{stage}.start").write_text(str(time.time()))
    with (directory / f"{stage}.log").open("wb") as log:
        with subprocess.Popen(COMMANDS[stage], stdout=subprocess.PIPE, stderr=subprocess.STDOUT) as child:
            for line in child.stdout:
                log.write(line)
                log.flush()
                sys.stdout.buffer.write(line)
                sys.stdout.buffer.flush()
            status = child.wait()
    (directory / f"{stage}.exit").write_text(str(status))
    return status


def counts(log):
    """Count completed suites once. Nested XCTest suites repeat the same totals."""
    total = skipped = 0
    for n, skip in re.findall(
        r"Test Suite 'All tests' passed[^\n]*\n\s*Executed (\d+) tests?, with (?:(\d+) tests? skipped and )?", log
    ):
        total += int(n)
        skipped += int(skip or 0)
    for n, skip in re.findall(r"Test run with (\d+) tests?[^\n]*?passed(?: with (\d+) tests? skipped)? after", log):
        total += int(n)
        skipped += int(skip or 0)
    total += sum(int(n) for n in re.findall(r"^Ran (\d+) tests? in ", log, re.M))
    skipped += sum(int(n) for n in re.findall(r"^OK \(skipped=(\d+)\)", log, re.M))
    total += len(re.findall(r"^PASS ", log, re.M))
    return total - skipped, skipped


def summary(directory, out):
    print("## RelayBar checks", file=out)
    print(f"Head `{os.getenv('HEAD_SHA', '')}` · Tested `{os.getenv('GITHUB_SHA', '')}`\n", file=out)
    print("| Stage | Result | Time | Passed | Skipped |\n|---|---|---:|---:|---:|", file=out)
    for name, command in COMMANDS.items():
        start = directory / f"{name}.start"
        end = directory / f"{name}.exit"
        if not start.exists():
            print(f"| {name} | Did not run | — | — | — |", file=out)
            continue
        elapsed = (end.stat().st_mtime if end.exists() else time.time()) - float(start.read_text())
        status = ("Passed" if end.read_text() == "0" else "Failed") if end.exists() else "Interrupted"
        path = directory / f"{name}.log"
        log = path.read_text(errors="replace") if path.exists() else ""
        passed, skipped = counts(log) if name in TESTS and status == "Passed" else ("—", "—")
        print(f"| {name} | {status} | {elapsed:.0f}s | {passed} | {skipped} |", file=out)
        if status == "Passed":
            continue
        # Keep arbitrary test input and diagnostic bodies out of rendered Markdown.
        print(f"| Reproduce | `{shlex.join(command)}` | | | |", file=out)
        lines = log.splitlines()
        errors = (": error:", "error:", "::error::", "FAIL ", "FAIL:", " failed at ")
        first = next((i for i, line in enumerate(lines, 1) if any(e in line for e in errors)), None)
        if first:
            print(f"| First error | See {name} log, output line {first} | | | |", file=out)
        tests = re.findall(r"(?:Test Case '-\[\S+ |Test )([a-zA-Z0-9_]+)(?:\]'|\([^\n]*?\)) started", log)
        if tests:
            print(f"| Last test started | `{tests[-1]}` | | | |", file=out)


if __name__ == "__main__":
    root = Path(os.environ["RUNNER_TEMP"]) / "relaybar-checks"
    root.mkdir(exist_ok=True)
    if sys.argv[1] == "summary":
        with open(os.environ["GITHUB_STEP_SUMMARY"], "a") as output:
            summary(root, output)
    else:
        sys.exit(run(root, sys.argv[1]))
