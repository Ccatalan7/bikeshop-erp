from pathlib import Path
import sys
from tempfile import TemporaryDirectory
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "scripts/db"))
import migration_order


class MigrationOrderTest(unittest.TestCase):
    def setUp(self):
        self.temporary = TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)

    def later(self, name, **files):
        for file, text in files.items():
            (self.root / f"{file[1:]}.sql").write_text(text, encoding="utf-8")
        return migration_order.born_later(self.root / f"{name}.sql", self.root.glob("*.sql"))

    def test_says_what_is_born_after_it(self):
        self.assertEqual(
            self.later(
                "20260102",
                _20260101="create function public.before() returns int language sql as $$ select 1 $$;",
                _20260102="select public.before(), public.after(1);",
                _20260103="create or replace function public.after(n int) returns int language sql as $$ select n $$;",
            ),
            {"after": "20260103.sql"},
        )

    def test_quiet_when_it_already_existed_or_is_only_named(self):
        self.assertEqual(
            self.later(
                "20260102",
                _20260101="create function public.shared() returns int language sql as $$ select 1 $$;",
                _20260102="-- antes de after()\ncreate function own() returns int language sql as $$ select shared() $$; select own();",
                _20260103="create or replace function public.shared() returns int language sql as $$ select 2 $$; "
                          "create or replace function public.own() returns int language sql as $$ select 3 $$; "
                          "create function public.after() returns int language sql as $$ select 4 $$;",
            ),
            {},
        )


if __name__ == "__main__":
    unittest.main()
