import importlib.util
import io
import os
from pathlib import Path
import signal
import subprocess
import sys
import tempfile
import time
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
SPEC = importlib.util.spec_from_file_location("ci", ROOT / "scripts/ci.py")
ci = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(ci)


class WorkflowTests(unittest.TestCase):
    def test_timeout_cleans_up_a_second_process_group_only_in_the_stage_session(self):
        # SwiftPM starts XCTest in its own group. Reproduce that layout without launching Xcode.
        for launcher in ("running", "exited"):
            with self.subTest(launcher=launcher):
                self.check_worker_cleanup(launcher)

    def check_worker_cleanup(self, state):
        launcher = """
import os, signal, sys
if os.fork() == 0:
    os.setpgrp()
    with open(sys.argv[1], "w") as marker:
        print(os.getpid(), os.getsid(0), file=marker)
elif sys.argv[2] == "exited":
    sys.exit(0)
signal.alarm(60)  # Emergency cleanup if the test process itself disappears.
signal.pause()
"""
        # The unrelated process must stay alive for the whole assertion, however
        # long diagnostics take. Closing our pipe also releases it on test failure.
        with tempfile.TemporaryDirectory() as tmp, subprocess.Popen(
            [sys.executable, "-c", "import sys; sys.stdin.buffer.read(1)"],
            stdin=subprocess.PIPE, start_new_session=True
        ) as unrelated:
            marker = Path(tmp) / "worker"
            command = [sys.executable, "-c", launcher, str(marker), state]
            try:
                with patch("builtins.print"), patch.dict(ci.COMMANDS, relaybar=command):
                    self.assertEqual(ci.run(Path(tmp), "relaybar", timeout=2), 124)
                worker, session = map(int, marker.read_text().split())
                self.assertNotEqual(worker, session)
                self.assertIsNone(unrelated.poll())
                deadline = time.monotonic() + 2
                while time.monotonic() < deadline:
                    try:
                        if os.getsid(worker) != session:
                            return
                    except ProcessLookupError:
                        return
                    time.sleep(0.02)
                os.kill(worker, signal.SIGKILL)
                self.fail("the test worker outlived its stage")
            finally:
                unrelated.stdin.close()

    def test_deadline_stops_stuck_stage_and_keeps_its_diagnostics(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp)
            command = [sys.executable, "-c", "import time; time.sleep(60)"]
            with patch("builtins.print"), patch.dict(ci.COMMANDS, relaybar=command), \
                    patch.object(ci, "active_tests", return_value=["PlugInTests.testLaunch"]) as sample:
                self.assertEqual(ci.run(path, "relaybar", timeout=1), 124)
            with self.assertRaises(ProcessLookupError):
                os.kill(sample.call_args.args[0], 0)
            out = io.StringIO()
            ci.summary(path, out)
            self.assertIn("relaybar | Timed out", out.getvalue())
            self.assertIn("PlugInTests.testLaunch", out.getvalue())

    def test_stage_preserves_the_command_exit_status(self):
        with tempfile.TemporaryDirectory() as tmp, \
                patch.dict(ci.COMMANDS, shared=[sys.executable, "-c", "raise SystemExit(7)"]):
            self.assertEqual(ci.run(Path(tmp), "shared"), 7)
            self.assertEqual((Path(tmp) / "shared.exit").read_text(), "7")

    def test_workflow_runs_every_stage_once_in_order(self):
        workflow = (ROOT / ".github/workflows/ci.yml").read_text()
        commands = [line.split()[-1] for line in workflow.splitlines()
                    if "run: python3 scripts/ci.py " in line]
        self.assertEqual(commands, [*ci.COMMANDS, "summary"])
        self.assertIn("if: always()", workflow)
        self.assertIn("timeout-minutes: 35", workflow)
        for name in ci.TESTS:
            self.assertIn("timeout-minutes: 15\n        run: python3 scripts/ci.py " + name, workflow)

    def test_mobile_stage_serializes_tests_without_filtering_them_or_limiting_build_jobs(self):
        with tempfile.TemporaryDirectory() as tmp:
            swift = Path(tmp) / "swift"
            swift.write_text("#!/bin/sh\nprintf '%s\\n' \"$@\"\n")
            swift.chmod(0o755)
            env = dict(os.environ, PATH=tmp + ":" + os.environ["PATH"], SWIFT_JOBS="4")
            result = subprocess.run(ci.COMMANDS["mobile-package"], cwd=ROOT, env=env,
                                    capture_output=True, text=True, check=True, timeout=5)
            args = result.stdout.splitlines()
            self.assertEqual(args[args.index("--jobs") + 1], "4")
            self.assertIn("--no-parallel", args)
            self.assertNotIn("--parallel", args)
            self.assertNotIn("--filter", args)
            self.assertNotIn("--skip", args)

    def test_selector_requires_exact_build_and_swift_version(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp)
            (path / "Platforms/MacOSX.platform").mkdir(parents=True)
            env = dict(os.environ, PATH=tmp + ":" + os.environ["PATH"],
                       GITHUB_ENV=str(path / "selected"), GITHUB_STEP_SUMMARY=str(path / "summary"),
                       DEVELOPER_DIR=tmp)
            for tool, command in (("xcodebuild", 'echo "Xcode 27.3"; echo "Build version $BUILD"'),
                                  ("xcrun", 'echo "Apple Swift version $SWIFT (test)"')):
                (path / tool).write_text("#!/bin/sh\n" + command + "\n")
                (path / tool).chmod(0o755)
            for build, swift, good in [("27C47", "6.2", False), ("27C47", "6.4.40", False),
                                       ("27B52", "6.4.4", False), ("27C47", "6.4.4", True)]:
                result = subprocess.run(["bash", ROOT / "scripts/select-ci-xcode.sh"],
                                        env=dict(env, BUILD=build, SWIFT=swift), capture_output=True)
                self.assertEqual(result.returncode == 0, good, result.stderr)
                self.assertEqual((path / "selected").exists(), good)
            self.assertEqual((path / "selected").read_text(), f"DEVELOPER_DIR={tmp}\n")

    def test_hosted_image_prefers_release_and_only_accepts_a_verified_fallback(self):
        with tempfile.TemporaryDirectory() as tmp:
            apps = Path(tmp)
            selected, summary = apps / "selected", apps / "summary"
            for name in ("xcodebuild", "xcrun"):
                tool = apps / name
                tool.write_text(f'#!/bin/sh\ncat "$DEVELOPER_DIR/{name}"\n')
                tool.chmod(0o755)

            def install(name, version, build, swift):
                developer = apps / f"Xcode{name}.app/Contents/Developer"
                (developer / "Platforms/MacOSX.platform").mkdir(parents=True, exist_ok=True)
                (developer / "xcodebuild").write_text(f"Xcode {version}\nBuild version {build}\n")
                (developer / "xcrun").write_text(f"Apple Swift version {swift} (test)\n")
                return developer

            # Reproduce GitHub's 20261123.0387 image, including its older default.
            default = install("", "27.1", "27A9275", "6.4")
            fallback = install("_27.2", "27.2", "27B52", "6.4.2")

            def select(*args, developer=default):
                selected.unlink(missing_ok=True)
                summary.unlink(missing_ok=True)
                env = dict(os.environ, PATH=tmp + ":" + os.environ["PATH"],
                           GITHUB_ENV=str(selected), GITHUB_STEP_SUMMARY=str(summary),
                           DEVELOPER_DIR=str(developer))
                return subprocess.run([*ci.COMMANDS["setup"][:2], *args], cwd=ROOT, env=env,
                                      capture_output=True, text=True)

            self.assertNotEqual(select(developer=fallback).returncode, 0)
            hosted = [*ci.COMMANDS["setup"][2:], apps]
            result = select(*hosted)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(selected.read_text(), f"DEVELOPER_DIR={fallback}\n")
            self.assertIn("6.4.2", summary.read_text())
            self.assertIn("::notice::", result.stdout)

            release = install("_27.3", "27.3", "27C47", "6.4.4")
            self.assertEqual(select(*hosted).returncode, 0)
            self.assertEqual(selected.read_text(), f"DEVELOPER_DIR={release}\n")
            self.assertIn("6.4.4", summary.read_text())

            install("_27.3", "27.3", "27C47", "6.4.40")
            for build, swift in [("27B52", "6.4.20"), ("27B53", "6.4.2")]:
                install("_27.2", "27.2", build, swift)
                self.assertNotEqual(select(*hosted).returncode, 0)
                self.assertFalse(selected.exists())

    def test_counts_include_only_completed_top_level_suites(self):
        log = """Test Suite 'Example' passed at 12
            Executed 3 tests, with 1 test skipped and 0 failures
Test Suite 'All tests' passed at 12
            Executed 3 tests, with 1 test skipped and 0 failures
Test run with 12 tests in 1 suite passed after 1 second.
Ran 5 tests in 1s
OK (skipped=2)
PASS WebKit check
"""
        self.assertEqual(ci.counts(log), (18, 3))

    def test_failure_and_interruption_keep_reproduction_details(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp)
            for name in ["shared", "relaybar"]:
                (path / f"{name}.start").write_text(str(time.time()))
            (path / "shared.exit").write_text("7")
            (path / "shared.log").write_text("source.swift: error: private data\n")
            (path / "relaybar.log").write_text("Test Case '-[Suite.Class testStopped]' started.\n")
            out = io.StringIO()
            ci.summary(path, out)
            self.assertIn("shared | Failed", out.getvalue())
            self.assertIn("output line 1", out.getvalue())
            self.assertNotIn("private data", out.getvalue())
            self.assertIn("relaybar | Interrupted", out.getvalue())
            self.assertIn("testStopped", out.getvalue())
            self.assertIn("./scripts/test.sh --stage relaybar", out.getvalue())
            self.assertIn("release | Did not run", out.getvalue())


class FixtureLifetimeTests(unittest.TestCase):
    def test_fake_master_releases_pipe_when_owner_exits(self):
        fixture = ROOT / "Apps/RelayBar/Tests/Fixtures/fake-ssh.sh"
        # The owner waits for our signal before exiting. Only the fixture can
        # keep the output pipe open after the owner has gone.
        launcher = """
import subprocess, sys
child = subprocess.Popen(sys.argv[1:])
print(child.pid, flush=True)
sys.stdin.readline()
"""
        with tempfile.TemporaryDirectory() as tmp:
            for waiting in (True, False):
                with self.subTest(waiting=waiting):
                    path = Path(tmp)
                    env = dict(os.environ, RELAYBAR_FAKE_SSH_PID=str(path / "pid"),
                               RELAYBAR_FAKE_SSH_IGNORE_MASTER_TERM="1",
                               RELAYBAR_FAKE_SSH_READY_FILE=str(path / "hold") if waiting else "")
                    with subprocess.Popen([sys.executable, "-c", launcher, fixture, "-M", "-S", path / "socket"],
                                          stdin=subprocess.PIPE, stdout=subprocess.PIPE, env=env) as owner:
                        pid = int(owner.stdout.readline())
                        try:
                            deadline = time.monotonic() + 5
                            marker = path / ("pid" if waiting else "socket")
                            while not marker.exists() and time.monotonic() < deadline:
                                time.sleep(0.01)
                            self.assertTrue(marker.exists())
                            owner.stdin.write(b"\n")
                            owner.stdin.flush()
                            owner.wait(timeout=5)
                            owner.communicate(timeout=5)
                            self.assertFalse((path / "pid").exists())
                            self.assertFalse((path / "socket").exists())
                        finally:
                            if owner.poll() is None:
                                owner.terminate()
                            if (path / "pid").exists():
                                try:
                                    os.kill(pid, signal.SIGKILL)
                                except ProcessLookupError:
                                    pass
