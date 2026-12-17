"""Run one GitHub Actions step. Keep its log on the runner for the final summary."""
import os
from pathlib import Path
import re
import shlex
import signal
import subprocess
import sys
import tempfile
import time

TESTS = ("scripts", "transport", "shared", "relaybar", "mobile-package", "webkit")
COMMANDS = {
    "setup": ["bash", "scripts/select-ci-xcode.sh", "--hosted"],
    "compile": ["xcrun", "swift", "build", "--package-path", "Apps/RelayBar",
                "--build-tests", "-Xswiftc", "-warnings-as-errors"],
    **{name: ["./scripts/test.sh", "--stage", name] for name in TESTS},
    "release": ["xcodebuild", "-project", "Apps/RelayBar/RelayBar.xcodeproj",
                "-scheme", "RelayBar", "-configuration", "Release",
                "-destination", "platform=macOS", "CODE_SIGNING_ALLOWED=NO", "build"],
}


def stage_processes(session):
    """SwiftPM puts XCTest in a separate process group within our private session."""
    # On a busy Mac, ps can block on executable paths even past its timeout.
    # Only request short names for our user. The session ID determines ownership.
    result = subprocess.run(["pgrep", "-l", "-u", str(os.geteuid()), "."],
                            stdout=subprocess.PIPE, text=True, errors="replace", timeout=4)
    if result.returncode == 1:  # No processes left for this user outside pgrep's ancestry.
        return
    result.check_returncode()
    for line in result.stdout.splitlines():
        fields = line.split(None, 1)
        if len(fields) != 2 or not fields[0].isdigit():
            continue
        pid = int(fields[0])
        try:
            if os.getsid(pid) == session:
                yield pid, Path(fields[1]).name
        except (ProcessLookupError, PermissionError):
            continue


def stop_stage(child):
    # Stop the launcher first so it can't start more work. Session membership survives reparenting.
    try:
        os.killpg(child.pid, signal.SIGKILL)
    except (ProcessLookupError, PermissionError):
        # macOS can return EPERM when the group's only member has already exited.
        # Popen checks for exit before signalling. Still collect workers holding the pipe open.
        child.kill()
    try:
        for pid, _ in stage_processes(child.pid):
            if pid == child.pid:
                continue
            try:
                os.kill(pid, signal.SIGKILL)
            except ProcessLookupError:
                pass
            except PermissionError:
                print("::warning::Could not stop a CI session worker", flush=True)
    except (OSError, subprocess.SubprocessError) as error:
        print(f"::warning::Could not finish CI session cleanup: {error}", flush=True)


def active_tests(session):
    """Look for a test on a stuck runner's stack, even when SwiftPM buffers stdout."""
    for child, name in stage_processes(session):
        if name != "xctest":
            continue
        # No raw stack traces or paths in the job summary.
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "trace"
            subprocess.run(["sample", str(child), "1", "10", "-file", str(path)],
                           capture_output=True, check=True, timeout=6)
            return sorted(set(re.findall(r"\b\w+Tests[. ]test\w+", path.read_text(errors="replace"))))[:5]
    return []


def expired(*_):
    raise TimeoutError("CI stage exceeded its time budget")


def cancelled(signum, _):
    raise SystemExit(128 + signum)


def run(directory, stage, timeout=14 * 60):
    # A start marker with no exit status identifies an interrupted step.
    if stage == "setup":
        timeout = min(timeout, 90)
    (directory / f"{stage}.start").write_text(str(time.time()))
    with (directory / f"{stage}.log").open("wb") as log:
        with subprocess.Popen(COMMANDS[stage], stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                              start_new_session=True, env=dict(os.environ, NSUnbufferedIO="YES")) as child:
            previous = signal.signal(signal.SIGALRM, expired)
            previous_term = signal.signal(signal.SIGTERM, cancelled)
            signal.alarm(timeout)
            try:
                for line in child.stdout:
                    log.write(line)
                    log.flush()
                    sys.stdout.buffer.write(line)
                    sys.stdout.buffer.flush()
                status = child.wait()
            except TimeoutError:
                print(f"::error::{stage} timed out after {timeout}s", flush=True)
                try:
                    names = active_tests(child.pid)
                    if names:
                        print("Sampled tests:", *names, flush=True)
                        (directory / f"{stage}.sample").write_text(", ".join(names))
                except (OSError, ValueError, subprocess.SubprocessError):
                    print("Could not sample the test process", flush=True)
                status = 124
            finally:
                signal.alarm(0)
                signal.signal(signal.SIGALRM, previous)
                signal.signal(signal.SIGTERM, previous_term)
                if child.returncode is None:
                    stop_stage(child)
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
    revision = os.getenv("GITHUB_SHA", "local")
    print(f"Head `{os.getenv('HEAD_SHA') or revision}` · Tested `{revision}`\n", file=out)
    print("| Stage | Result | Time | Passed | Skipped |\n|---|---|---:|---:|---:|", file=out)
    for name, command in COMMANDS.items():
        start = directory / f"{name}.start"
        end = directory / f"{name}.exit"
        if not start.exists():
            print(f"| {name} | Did not run | — | — | — |", file=out)
            continue
        elapsed = (end.stat().st_mtime if end.exists() else time.time()) - float(start.read_text())
        status = "Interrupted"
        if end.exists():
            status = {"0": "Passed", "124": "Timed out"}.get(end.read_text(), "Failed")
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
        first = next((i for i, line in enumerate(lines, 1)
                      if "CoreData: error:" not in line and any(e in line for e in errors)), None)
        if first:
            print(f"| First error | See {name} log, output line {first} | | | |", file=out)
        tests = re.findall(r"(?:Test Case '-\[\S+ |Test )([a-zA-Z0-9_]+)(?:\]'|\([^\n]*?\)) started", log)
        if tests:
            print(f"| Last test started | `{tests[-1]}` | | | |", file=out)
        sample = directory / f"{name}.sample"
        if sample.exists():
            print(f"| Sampled tests | `{sample.read_text()}` | | | |", file=out)


if __name__ == "__main__":
    root = Path(os.environ["RUNNER_TEMP"]) / "relaybar-checks"
    root.mkdir(exist_ok=True)
    if sys.argv[1] == "summary":
        with open(os.environ["GITHUB_STEP_SUMMARY"], "a") as output:
            summary(root, output)
    else:
        sys.exit(run(root, sys.argv[1]))
