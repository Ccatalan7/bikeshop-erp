"""Offline regression tests for the pgTAP runner. No database or network."""
from contextlib import nullcontext, redirect_stdout
from io import StringIO
from pathlib import Path
import sys
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "scripts/db"))
import shape_suite as suite


class TapTest(unittest.TestCase):
    def test_diagnostics_are_separate_and_a_late_plan_is_valid(self):
        for tap in ("1..2\nok 1\nok 2", "ok 1\nok 2\n1..2"):
            result = suite.evaluate("test", tap, "psql:<stdin>:12: NOTICE: ok 3", 0)
            self.assertTrue(result.ok)
            self.assertEqual((result.passed, result.plan), (2, 2))

    def test_plan_is_a_contract(self):
        for tap in ("", "ok 1", "1..0", "1..2\nok 1", "1..1\nok 1\nok 2",
                    "1..1\nok 1\n1..1", "1..2\nok 1\nok 1", "1..2\nok 1\nok 3",
                    "1..1\nnot ok 1", "1..1\nok 1 # SKIP pending",
                    "1..1\nok 1\nBail out!"):
            with self.subTest(tap=tap):
                self.assertFalse(suite.evaluate("test", tap, "", 0).ok)

    def test_psql_failure_after_last_assertion(self):
        for err, status in (("psql:<stdin>:3: ERROR: test", 0),
                            ("psql:<stdin>:4: error: missing file", 0),
                            ("FATAL: test", 0), ("", 3)):
            self.assertFalse(suite.evaluate("test", "1..1\nok 1", err, status).ok)
            self.assertFalse(suite.evaluate("guard", "", err, status, tap=False).ok)

    def test_workers_finish_after_red_and_never_mix_candidates(self):
        paths = [Path(p) for p in ("first.sql", "other.sql", "future.sql")]
        log = StringIO()
        called = []

        def common(_, db, path):
            called.append(path)
            return suite.evaluate(str(path), "1..1\nok 1", "", int(path == paths[0]))

        later = suite.evaluate(str(paths[2]), "1..1\nok 1", "", 0)
        migration = Path("future_change.sql")
        with patch.object(suite, "copies", return_value=nullcontext(["a", "b"])), \
                patch.object(suite, "run_case", side_effect=common), \
                patch.object(suite, "candidate", return_value=later) as candidate, \
                redirect_stdout(StringIO()):
            passed = suite.run_clock("local", "base", paths, log, "actual", 2, False,
                                     {paths[2]: migration})
        self.assertCountEqual(called, paths[:2])
        candidate.assert_called_once_with("local", "base", migration, paths[2], log)
        self.assertEqual(passed, 2)
        self.assertIn("first.sql .. FAILED", log.getvalue())


class DiscoveryTest(unittest.TestCase):
    def setUp(self):
        temp = TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.stamp = "production=20261219100000.1069.eb120459 runner=test"

    def source(self, name, text=""):
        file = self.root / (name + ".sql")
        file.parent.mkdir(parents=True, exist_ok=True)
        file.write_text(text)
        return file

    def test_legacy_stamp_and_undeployed_hole(self):
        new = self.source("20261220050000_new")
        self.source("20261219100000_old")
        self.source("README")
        flow = self.source("20261220010000_flow")
        google = self.source("20260728200000_google")
        first = self.source("20261219110000_first")
        pending, separate = suite.pending(self.stamp, self.root)
        self.assertEqual(pending, [first, new])
        self.assertEqual(set(separate.values()), {google, flow})

    def test_manifest_reveals_backdated_migrations_and_retires_exceptions(self):
        self.source("20260701000000_before_stamps")
        self.source("20260728200000_google")
        self.source("20261219100000_last")
        backdated = self.source("20261219090000_missing")
        stamped = self.stamp + " versions=20260728200000:20261219100000"
        self.assertEqual(suite.pending(stamped, self.root), ([backdated], {}))

    def test_invalid_stamp_or_duplicate_pending_number_fails(self):
        for stamp in ("", self.stamp + " versions=20261219090000",
                      self.stamp + " versions=bad:20261219100000"):
            with self.assertRaises(ValueError):
                suite.pending(stamp, self.root)
        self.source("20261219110000_a")
        self.source("20261219110000_b")
        with self.assertRaises(ValueError):
            suite.pending(self.stamp, self.root)

    def test_relative_includes_must_resolve_recursively(self):
        top = self.source("file", r"\ir fixtures/inner.sql")
        self.source("fixtures/inner", r"\ir ../leaf.sql")
        with self.assertRaises(FileNotFoundError):
            suite.expand(top)
        leaf = self.source("leaf", "select 1;")
        self.assertEqual(suite.expand(top), b"select 1;")
        leaf.write_text(r"\ir file.sql")
        with self.assertRaises(ValueError):
            suite.expand(top)


if __name__ == "__main__":
    unittest.main()
