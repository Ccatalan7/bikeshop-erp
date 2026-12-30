"""Avisa si una migración usa una función que nace en otra con número mayor.

Una copia de la base las aplica por su número. El 2026-12-29 dos copias de trabajo
desplegaron el mismo día: `20261231044000` usaba una función de `20261231160000`, que ya
estaba en producción, y la suite entera se cayó al aplicarlas en orden (R-312).

    python3 -B scripts/db/migration_order.py supabase/migrations/<archivo>.sql
"""
from pathlib import Path
import re
import sys

BORN = re.compile(r"create\s+(?:or\s+replace\s+)?function\s+(?:(public|private)\.)?\"?([a-z0-9_]+)\"?\s*\(", re.I)
COMMENT = re.compile(r"--[^\n]*|/\*.*?\*/", re.S)


def born_in(text):
    return {name.lower() for _, name in BORN.findall(text)}


def born_later(migration, others):
    """`{función: archivo}` de lo que [migration] llama y recién nace después de ella."""
    code = COMMENT.sub(" ", migration.read_text(encoding="utf-8"))
    called = {word.lower() for word in re.findall(r"\b([a-z0-9_]+)\s*\(", code, re.I)}
    known, later = born_in(code), {}
    for other in sorted(others):
        if other.name == migration.name:
            continue
        names = born_in(other.read_text(encoding="utf-8", errors="replace"))
        if other.name < migration.name:
            known |= names
        else:
            for name in names & called:
                later.setdefault(name, other.name)
    return {name: where for name, where in sorted(later.items()) if name not in known}


def main():
    migration = Path(sys.argv[1]).resolve()
    schema = migration.parent.parent / "remote_schema.sql"
    later = born_later(migration, migration.parent.glob("*.sql"))
    before = born_in(schema.read_text(encoding="utf-8", errors="replace")) if schema.exists() and later else set()
    later = {name: where for name, where in later.items() if name not in before}
    for name, where in later.items():
        print(f"AVISO: {migration.name} usa {name}, que nace en {where}: en una copia de la base no se puede aplicar.")
    if later:
        print("  Antes de desplegarla, dale un número mayor que ése.")
    return 1 if later else 0


if __name__ == "__main__":
    sys.exit(main())
