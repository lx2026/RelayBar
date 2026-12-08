import importlib.util
import io
import re
import tempfile
import unittest
from contextlib import redirect_stderr, redirect_stdout
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SPEC = importlib.util.spec_from_file_location("parity", ROOT / "scripts/parity.py")
parity = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(parity)

HEADER = "| Behaviour | RelayBar | Mobile | Where decided | Status | Direction |\n|---|---|---|---|---|---|\n"


class ParityLedgerTests(unittest.TestCase):
    def run_main(self, path):
        out, err = io.StringIO(), io.StringIO()
        with redirect_stdout(out), redirect_stderr(err):
            code = parity.main(path)
        return code, out.getvalue(), err.getvalue()

    def test_the_ledger_compares_relaybar_and_mobile_with_nothing_to_fix(self):
        code, out, err = self.run_main(parity.LEDGER)
        self.assertEqual(code, 0, err)
        rows, malformed = parity.behaviour_rows(parity.LEDGER.read_text())
        self.assertEqual(malformed, [])
        self.assertGreater(len(rows), 30)
        self.assertIn("Ledger rows to fix: 0", out)
        # AGENTS.md: a row may rest at Mobile only, RelayBar only or To fix only while a task that closes it is active,
        # so such a row must link an active task spec (one directly in docs/task-specs/, not archived).
        for row in rows:
            if row["Status"] in {"Same", "Different on purpose"}:
                continue
            self.assertIn(row["Status"], {"Mobile only", "RelayBar only", "To fix"}, row["Behaviour"])
            tasks = re.findall(r"\]\((\.\./\.\./task-specs/[^)/]+\.md)\)", row["Direction"])
            self.assertTrue(tasks, f"{row['Behaviour']}: {row['Status']} names no active task")
            for task in tasks:
                self.assertTrue((parity.LEDGER.parent / task).resolve().is_file(), f"{row['Behaviour']}: {task}")

    def test_a_row_to_fix_is_counted(self):
        text = HEADER + "| Order | Newest | Oldest | [x] | To fix | Match. |\n| Size | 1 | 1 | [x] | Same | Keep. |\n"
        rows, malformed = parity.behaviour_rows(text)
        self.assertEqual(malformed, [])
        self.assertEqual(sum(row["Status"] == "To fix" for row in rows), 1)

    def test_a_third_app_column_is_refused(self):
        old = ("| Behaviour | RelayBar | Other | Mobile | Where decided | Status | Direction |\n|---|---|---|---|---|---|---|\n"
               "| Order | Newest | Same | Same | [x] | Same | Keep. |\n")
        rows, malformed = parity.behaviour_rows(old)
        self.assertEqual(rows, [])
        self.assertEqual(len(malformed), 2)

    def test_a_short_row_fails_the_check(self):
        ledger = parity.LEDGER.read_text().replace(
            "| Video formats | MP4, MOV, M4V | MP4, MOV, M4V |", "| Video formats | MP4, MOV, M4V |", 1)
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "ledger.md"
            path.write_text(ledger.replace("]: ../../../", f"]: {ROOT}/"))
            code, _, err = self.run_main(path)
        self.assertEqual(code, 1)
        self.assertIn("Video formats", err)


if __name__ == "__main__":
    unittest.main()
