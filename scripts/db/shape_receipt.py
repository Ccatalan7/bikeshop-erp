"""Evidence for one complete, successful production-shape suite, local only."""

import argparse
from datetime import datetime, timezone
from hashlib import sha256
import json
from pathlib import Path
import re
import sys
from tempfile import NamedTemporaryFile

RECEIPT = Path(".tmp/db/shape-suite.json")
CLOCKS = ("actual", "noche", "fin-de-mes")
INCLUDE = re.compile(rb"^[ \t]*\\ir[ \t]+(\S+)[ \t\r]*$", re.MULTILINE)


def _digest(value):
    return sha256(json.dumps(value, sort_keys=True).encode()).hexdigest()


def _inputs(root, stamp, migrations, tests, clocks, isolated):
    # Worktree bytes, including uncommitted changes. A commit or a change to
    # the release notes alone should not invalidate a run.
    if not stamp or sorted(clocks) != sorted(CLOCKS):
        raise ValueError("Faltan el sello de la plantilla o los tres relojes.")
    if not set(isolated).issubset(tests) or set(isolated.values()).intersection(migrations):
        raise ValueError("Las candidatas deben quedar fuera de la base común")
    sources = set()
    files = {}
    suites = sorted(p.relative_to(root).as_posix()
                    for p in (root / "supabase/tests").glob("*.sql"))
    if not suites or sorted(tests) != suites:
        raise ValueError("La lista probada no coincide con la suite completa.")

    db = root / "scripts/db"
    sources.update(db / name for name in (
        "test_production_shape.sh", "deploy_invariants.sql", "lib.sh",
    ))
    for pattern in ("shape_*.py", "shape_*.sh", "shape_*.c"):
        sources.update(db.glob(pattern))
    # A new migration in the queue can change the shape that was exercised.
    sources.update((root / "supabase/migrations").glob("[0-9]*.sql"))
    sources.update(root / p for p in migrations)
    sources.update(root / p for p in suites)
    while sources:
        path = sources.pop().resolve()
        key = path.relative_to(root).as_posix()
        if key in files:
            continue
        data = path.read_bytes()
        files[key] = sha256(data).hexdigest()
        if path.suffix == ".sql":
            # Includes also live outside supabase/tests, e.g. inventory SQL.
            for included in INCLUDE.findall(data):
                sources.add(path.parent / included.decode())

    return dict(template=stamp, applied=migrations, tests=suites, isolated=isolated,
                clocks=list(clocks), files=files)


def _save(root, record):
    destination = root / RECEIPT
    destination.parent.mkdir(parents=True, exist_ok=True)
    with NamedTemporaryFile(mode="w", dir=destination.parent, delete=False) as f:
        json.dump(record, f, indent=2, sort_keys=True)
        f.write("\n")
    Path(f.name).replace(destination)
    return destination


def capture(root, template_stamp, migrations, tests, clocks, isolated=None):
    """Before applying SQL, bind the run to its exact inputs."""
    root = Path(root).resolve()

    def relative(paths):
        return [(root / p).resolve().relative_to(root).as_posix() for p in paths]

    isolated = isolated or {}
    separate = dict(zip(relative(isolated), relative(isolated.values())))
    inputs = _inputs(root, template_stamp, relative(migrations), relative(tests), clocks, separate)
    # Even a failed rerun of the same files must supersede an old green.
    _save(root, {"status": "running", "sha256": _digest(inputs)})
    return root, inputs


def _refresh(root, inputs):
    return _inputs(root, inputs["template"], inputs["applied"],
                   inputs["tests"], inputs["clocks"], inputs["isolated"])


def _validate(root, inputs, passed):
    if passed != len(inputs["tests"]) * len(CLOCKS):
        raise ValueError("Faltan pruebas de la suite completa.")
    current = _refresh(root, inputs)
    if inputs != current:
        old, new = inputs["files"], current["files"]
        changed = sorted(p for p in old.keys() | new.keys() if old.get(p) != new.get(p))
        raise ValueError("Cambió lo probado: " + ", ".join(changed[:4]))


def write(snapshot, passed, seconds):
    """Called only after invariants, every file and every clock passed."""
    root, inputs = snapshot
    _validate(root, inputs, passed)
    return _save(root, dict(status="passed", inputs=inputs, sha256=_digest(inputs),
                            passed=passed, seconds=round(seconds, 2),
                            at=datetime.now(timezone.utc).isoformat()))


def check(root, migration):
    root = Path(root).resolve()
    receipt = root / RECEIPT
    if not receipt.is_file():
        raise ValueError("Falta el recibo de la suite completa de la base.")
    record = json.loads(receipt.read_text())
    if record["status"] != "passed" or _digest(record["inputs"]) != record["sha256"]:
        raise ValueError("La última suite completa de la base no dejó un recibo verde.")
    inputs = record["inputs"]
    target = (root / migration).resolve().relative_to(root).as_posix()
    if target not in inputs["applied"]:
        raise ValueError(f"La suite no aplicó {target} en la copia.")
    _validate(root, inputs, record["passed"])


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", required=True, metavar="MIGRATION")
    args = parser.parse_args()
    try:
        check(Path(__file__).resolve().parents[2], args.check)
    except (OSError, KeyError, TypeError, ValueError) as error:
        print(f"Recibo de pruebas: {error}", file=sys.stderr)
        sys.exit(1)
