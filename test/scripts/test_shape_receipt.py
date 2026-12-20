"""Local receipt and deploy warning. Never runs the deployment script."""

import json
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory
import unittest

DB = Path(__file__).resolve().parents[2] / "scripts/db"
sys.path.insert(0, str(DB))
import shape_receipt as suite


class SuiteReceiptTest(unittest.TestCase):
    def setUp(self):
        temp = TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.tests = ["supabase/tests/one.sql", "supabase/tests/two.sql"]
        self.sql = "supabase/migrations/20261220060000_new.sql"
        self.older = "supabase/migrations/20261220050000_old.sql"
        self.stamp = "production=20261220050000.1.abc12345 runner=abc12345"
        for path in (self.sql, self.older, "scripts/db/shape_clock.c",
                     "scripts/db/test_production_shape.sh", "scripts/db/lib.sh",
                     "scripts/db/deploy_invariants.sql", self.tests[1]):
            self.put(path)
        self.put(self.tests[0], r"\ir fixtures/inner.sql")
        self.put("supabase/tests/fixtures/inner.sql", r"\ir ../../../scripts/input.sql")
        self.put("scripts/input.sql")
        self.put("scripts/db/shape_receipt.py", (DB / "shape_receipt.py").read_text())

    def put(self, name, text="-- check"):
        path = self.root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)

    def capture(self):
        return suite.capture(self.root, self.stamp, [self.sql],
                             [self.root / p for p in self.tests], suite.CLOCKS)

    def green(self):
        return suite.write(self.capture(), 6, 1.25)

    def test_applied_file_only_and_no_docs(self):
        record = json.loads(self.green().read_text())
        self.assertEqual(record["inputs"]["template"], self.stamp)
        self.assertEqual(record["inputs"]["applied"], [self.sql])
        self.assertEqual(record["passed"], 6)
        self.put("docs/change.md")
        suite.check(self.root, self.sql)
        with self.assertRaisesRegex(ValueError, "no aplicó"):
            suite.check(self.root, self.older)

    def test_every_file_and_clock(self):
        for tests, clocks in [(self.tests[:1], suite.CLOCKS),
                              (self.tests[:1] * 2, suite.CLOCKS),
                              (self.tests, suite.CLOCKS[:1] * 3)]:
            with self.assertRaises(ValueError):
                suite.capture(self.root, self.stamp, [], tests, clocks)
        self.green()
        with self.assertRaises(ValueError):
            suite.write(self.capture(), 5, 1)
        with self.assertRaises(ValueError):
            suite.check(self.root, self.sql)

    def test_inputs_must_survive_the_run(self):
        snapshot = self.capture()
        self.put("supabase/tests/new.sql")
        with self.assertRaises(ValueError):
            suite.write(snapshot, 6, 1)

    def test_changed_or_added_inputs(self):
        for path in (self.sql, "scripts/input.sql", "scripts/db/shape_clock.c",
                     "scripts/db/shape_suite.py", "scripts/db/test_production_shape.sh",
                     "scripts/db/deploy_invariants.sql",
                     "supabase/migrations/20261220070000_after.sql"):
            with self.subTest(file=path):
                self.green()
                self.put(path, "-- updated")
                with self.assertRaisesRegex(ValueError, path):
                    suite.check(self.root, self.sql)

    def test_isolated_candidate_is_not_a_deployment_receipt(self):
        separate = {self.tests[1]: self.older}
        snapshot = suite.capture(self.root, self.stamp, [self.sql], self.tests,
                                 suite.CLOCKS, separate)
        path = suite.write(snapshot, 6, 1)
        self.assertEqual(json.loads(path.read_text())["inputs"]["isolated"], separate)
        suite.check(self.root, self.sql)
        with self.assertRaisesRegex(ValueError, "no aplicó"):
            suite.check(self.root, self.older)
        with self.assertRaises(ValueError):
            suite.capture(self.root, self.stamp, [self.sql, self.older], self.tests,
                          suite.CLOCKS, separate)

    def test_changed_receipt(self):
        path = self.green()
        record = json.loads(path.read_text())
        record["inputs"]["template"] = "another template"
        path.write_text(json.dumps(record))
        with self.assertRaises(ValueError):
            suite.check(self.root, self.sql)

    def test_deploy_only_warns(self):
        # Only the local check, isolated from history, credentials and SQL.
        deploy = (DB / "deploy_migration.sh").read_text()
        start = deploy.index('if ! python3 -B "$DB_ROOT/scripts/db/shape_receipt.py"')
        end = deploy.index("\nfi\n", start) + 3
        self.assertLess(end, deploy.index('echo "Applying standalone migration'))
        guard = deploy[start:end]
        self.assertNotIn("query.sh", guard)

        def warning():
            result = subprocess.run(
                ["bash", "-c", 'set -eu\nDB_ROOT="$1"\nmigration_relative="$2"\n'
                 'migration_filename="${2##*/}"\n' + guard + '\necho continued',
                 "receipt-test", str(self.root), self.sql],
                check=True, capture_output=True, text=True)
            self.assertEqual(result.stdout.strip(), "continued")
            return result.stderr

        self.assertIn("AVISO", warning())
        self.green()
        self.assertEqual(warning(), "")
        self.put(self.sql, "-- changed")
        self.assertIn("AVISO", warning())


if __name__ == "__main__":
    unittest.main()
