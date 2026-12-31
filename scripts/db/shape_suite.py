"""Local stages of test_production_shape.sh. The shell owns the template and scratch."""
import argparse
from concurrent.futures import ThreadPoolExecutor
from contextlib import contextmanager, nullcontext
from dataclasses import dataclass
from pathlib import Path
import queue
import re
import subprocess
import sys
import time

import shape_receipt

ROOT = Path(__file__).resolve().parents[2]
TESTS = ROOT / "supabase/tests"
MIGRATIONS = ROOT / "supabase/migrations"
INVARIANTS = ROOT / "scripts/db/deploy_invariants.sql"
STANDING = TESTS / "workshop_recovery_reviews_every_effect.sql"
NO_SECRETS = b"delete from vault.decrypted_secrets; delete from vault.secrets;"
CLOCKS = shape_receipt.CLOCKS
TCP = {"supplier_relationship_foundation.sql", "search_documents_never_keep_an_old_sheet.sql",
       "two_note_the_same_transfer.sql", "two_confirm_the_same_transfer.sql"}


def label(path):
    return str(path.relative_to(ROOT)) if ROOT in path.parents else str(path)


def expand(path, parents=()):
    r"""psql reads stdin in Docker. Resolve each \ir relative to its own file."""
    path = path.resolve()
    if path in parents:
        raise ValueError(f"Ciclo de inclusiones en {path}")

    def include(match):
        return expand(path.parent / match[1].decode(), (*parents, path))

    return shape_receipt.INCLUDE.sub(include, path.read_bytes())


# R-37. These changes are not part of the deployed shape. A missing number
# below a later one is not evidence that the change has shipped.
DEFERRED = {
    "20260728200000": ("google_oauth_tenant_scope.sql",
                       "Google OAuth por taller espera el cambio coordinado de las funciones Edge (R-37)"),
}
STAMPING_SINCE = "20260817000000"


def pending(stamp, folder=MIGRATIONS):
    """Discover new and backdated migrations. Older dumps have only the watermark."""
    marker = re.match(r"production=(\d{14})\.", stamp)
    if not marker:
        raise ValueError("Falta la versión de la plantilla local")
    version = marker[1]
    versions = stamp.partition(" versions=")[2]
    sealed = set(versions.split(":")) if versions else None
    if sealed and (max(sealed) != version or
                   not all(re.fullmatch(r"\d{14}", n) for n in sealed)):
        raise ValueError("Inventario de migraciones incompleto")
    migrations, deferred = {}, {}
    for path in sorted(folder.glob("*.sql")):
        number = path.name[:14]
        if not re.fullmatch(r"\d{14}", number):
            continue
        if sealed and number in sealed:
            continue
        if number in DEFERRED:
            deferred[number] = path
            continue
        if number <= version and (sealed is None or number < STAMPING_SINCE):
            continue
        if not re.fullmatch(r"\d{14}_[a-z0-9_]+\.sql", path.name) or number in migrations:
            raise ValueError(f"Nombre o versión duplicada de migración: {path.name}")
        migrations[number] = path
    return list(migrations.values()), deferred


@dataclass
class Result:
    name: str
    output: str
    status: int
    passed: int
    plan: int
    skipped: int
    problem: str

    @property
    def ok(self):
        return not self.problem


def evaluate(name, out, err, status, tap=True):
    # Keep psql diagnostics on their own pipe. A NOTICE can otherwise
    # interrupt an "ok" or the plan in the middle of a line.
    errors = re.findall(r"^(?:psql:.*?: )?(?:ERROR|FATAL|PANIC|error):.*$", err, re.M)
    plans = re.findall(r"^1\.\.(\d+)\b", out, re.M)
    tests = re.findall(r"^(not ok|ok) (\d+)\b(.*)$", out, re.M)
    good = sum(t[0] == "ok" for t in tests)
    skipped = sum(bool(re.search(r"#\s*skip\b", t[2], re.I)) for t in tests)
    plan = int(plans[0]) if len(plans) == 1 else 0
    problems = []
    if status or errors:
        problems.append(f"psql {status}, errores {len(errors)}")
    if tap:
        if (not plan or len(tests) != plan or
                any(int(t[1]) != n for n, t in enumerate(tests, 1))):
            problems.append(f"plan {plans or '?'}, recibidas {len(tests)}")
        if len(tests) != good:
            problems.append(f"not ok {len(tests) - good}")
        if skipped:
            problems.append(f"omitidas {skipped}")
        if re.search(r'^Bail out!', out, re.M | re.I):
            problems.append("Bail out")
    return Result(name, out + "\n" + err, status, good, plan, skipped, ", ".join(problems))


def psql(container, db, sql, name, *, tap=False, tcp=False):
    command = ["docker", "exec", "-i", container, "psql", "-U", "postgres", "-d", db,
               "-X", "-qAt", "-v", "ON_ERROR_STOP=1", "-w"]
    if tap:
        # A deadlocked auxiliary connection used to hold the whole run.
        command.extend(["-c", "set statement_timeout = '120s'"])
    if tcp:
        # Inside the isolated clock server only. dblink verifies that the
        # second session actually authenticated with the fixture password.
        command[2:2] = ["-e", "PGPASSWORD=postgres"]
        command.extend(["-h", "127.0.0.1"])
    proc = subprocess.run(command + ["-f", "-"], input=sql, capture_output=True)
    return evaluate(name, proc.stdout.decode(errors="replace"),
                    proc.stderr.decode(errors="replace"), proc.returncode, tap)


def log_result(result, log, verbose):
    summary = f"{result.name} .. "
    if result.problem:
        summary += f"FAILED ({result.problem})"
    else:
        summary += f"ok ({result.passed}/{result.plan})" if result.plan else "ok"
    log.write(f"\n=== {summary}\n{result.output}\n")
    log.flush()
    if verbose or result.problem:
        print(summary, flush=True)
    if result.problem:
        lines = [s for s in result.output.splitlines() if re.match(
            r"^(?:not ok|#|Bail out!|(?:psql:.*?: )?(?:ERROR|FATAL|error|PANIC):|DETAIL:|CONTEXT:|HINT:)", s)]
        for line in (lines or result.output.splitlines()[-3:])[:40 if verbose else 5]:
            print(line[:400], flush=True)


@contextmanager
def copies(container, source, count):
    clones = []
    try:
        for i in range(count):
            name = f"{source}_w{i}"
            subprocess.run(["docker", "exec", container, "createdb", "-U", "postgres",
                            "-T", source, name], check=True)
            clones.append(name)
            setup = psql(container, "postgres",
                         f'alter database "{name}" set search_path=public,extensions;'.encode(), name)
            if not setup.ok:
                raise ValueError(setup.output)
        yield clones
    finally:
        for name in clones:
            subprocess.run(["docker", "exec", container, "dropdb", "-U", "postgres",
                            "--if-exists", "--force", name], check=True)


def run_case(container, database, path):
    try:
        return psql(container, database, expand(path), label(path), tap=True,
                    tcp=path.name in TCP)
    except (OSError, ValueError) as error:
        return Result(label(path), str(error), 1, 0, 0, 0, "sin ejecutar")


def candidate(container, db, migration, test, log):
    # Never install a pending feature into the shared shape, even as the
    # last test of a worker. The disposable sibling lives for one test.
    with copies(container, db, 1) as (isolated,):
        for sql in (migration, INVARIANTS):
            result = psql(container, isolated, sql.read_bytes(), label(sql))
            log_result(result, log, False)
            if not result.ok:
                return Result(label(test), result.name, 1, 0, 0, 0, "falló la preparación aislada")
        return run_case(container, isolated, test)


def run_clock(container, db, tests, log, clock, jobs, full, isolated):
    work = queue.Queue()
    results = queue.Queue()
    # Start longer suites early to reduce the tail without measuring on a
    # previous run. Every test gets its own psql process and transaction.
    common = [p for p in tests if p not in isolated]
    if full:
        common.sort(key=lambda item: -item.stat().st_size)
    for path in common:
        work.put(path)

    def worker(database):
        while True:
            try:
                path = work.get_nowait()
            except queue.Empty:
                return
            results.put(run_case(container, database, path))

    log.write(f"\n===== {clock} =====\n")
    start = time.monotonic()
    count = min(jobs, len(common))
    databases = copies(container, db, count) if full or count > 1 else nullcontext([db])
    with databases as workers:
        with ThreadPoolExecutor(len(workers)) as pool:
            tasks = [pool.submit(worker, name) for name in workers]
            seen = []
            while not all(t.done() for t in tasks) or not results.empty():
                try:
                    result = results.get(timeout=0.1)
                except queue.Empty:
                    continue
                seen.append(result)
                log_result(result, log, not full)
            for task in tasks:
                task.result()
    for path, migration in isolated.items():
        log.write(f"\n--- Candidata aislada {migration.name} ---\n")
        result = candidate(container, db, migration, path, log)
        seen.append(result)
        log_result(result, log, not full)
    if sorted(r.name for r in seen) != sorted(label(p) for p in tests):
        raise ValueError("Los archivos recibidos no coinciden con los pedidos")
    passed = sum(r.ok for r in seen)
    if full or clock != "actual":
        print(f"{clock}: {passed}/{len(tests)} archivos, {sum(r.passed for r in seen)} ok, "
              f"{sum(r.skipped for r in seen)} omitidas, {len(isolated)} candidatas aisladas, "
              f"{time.monotonic() - start:.1f} s", flush=True)
    return passed


def run(args, log):
    tests = sorted(TESTS.glob("*.sql")) if args.all else [p.resolve() for p in args.test]
    if not tests or (args.all and STANDING not in tests):
        raise ValueError("Faltan pruebas de la base")
    if STANDING not in tests:
        tests.append(STANDING)
    applies, deferred = pending(args.stamp) if args.all else ([], {})
    isolated = {TESTS / DEFERRED[n][0]: path for n, path in deferred.items()}
    if args.all:
        if set(isolated).difference(tests):
            raise ValueError("Falta una prueba declarada de migración pendiente")
        print(f"Plantilla {args.stamp.split()[0]}, {len(applies)} migraciones, "
              f"{len(tests)} archivos", flush=True)
        for number in deferred:
            print(f"Fuera de la base común: {number} · {DEFERRED[number][1]} "
                  f"({DEFERRED[number][0]} en copia aislada)", flush=True)
    # Keep repeated --apply arguments in focused rollback tests.
    applies.extend(item.resolve() for item in args.apply)
    clocks = CLOCKS if args.all and not args.clock else (args.clock or "actual",)
    log.write(f"Plantilla {args.stamp}\n")
    snapshot = None
    if clocks == CLOCKS:
        snapshot = shape_receipt.capture(ROOT, args.stamp, applies, tests, clocks, isolated)
    for path in applies:
        if not args.all:
            print(f"Applying {label(path)}", flush=True)
        result = psql(args.container, args.db, path.read_bytes(), label(path))
        log_result(result, log, False)
        if not result.ok:
            raise ValueError(f"Migración fallida. Sin ejecutar {len(tests)} archivos.")
    # A migration may create a secret (20261224120000). The copy has none, and
    # the restore suites take a filled vault for production and refuse to run.
    result = psql(args.container, args.db, NO_SECRETS, "vault sin secretos")
    log_result(result, log, False)
    if not result.ok:
        raise ValueError("No se pudo vaciar el vault de la copia")
    result = psql(args.container, args.db, INVARIANTS.read_bytes(), label(INVARIANTS))
    log_result(result, log, not args.all)
    if not result.ok:
        raise ValueError("Fallaron las comprobaciones del despliegue")
    jobs = args.jobs or (3 if args.all else 1)
    total = 0
    if args.all or args.clock or any(p.name in TCP for p in tests):
        from shape_clock import clock_server
        with clock_server(args.container, args.db) as set_clock:
            for clock in clocks:
                server = set_clock(clock)
                check = psql(server, args.db,
                             b"select now(), now() at time zone 'America/Santiago';", clock)
                log_result(check, log, False)
                if not check.ok:
                    raise ValueError(f"No se pudo leer el reloj {clock}")
                total += run_clock(server, args.db, tests, log, clock, jobs, args.all, isolated)
    else:
        total = run_clock(args.container, args.db, tests, log, "actual", jobs, False, {})
    if args.all:
        print(f"Total de archivos por reloj: {total}/{len(tests) * len(clocks)}")
    if total != len(tests) * len(clocks):
        return 1
    if snapshot:
        print(f"Recibo: {label(shape_receipt.write(snapshot, total, time.time()-args.start))}")
    return 0


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--container", required=True)
    parser.add_argument("--db", required=True)
    parser.add_argument("--log", type=Path, required=True)
    parser.add_argument("--stamp", required=True)
    parser.add_argument("--start", type=int, required=True)
    parser.add_argument("--test", action="append", type=Path, default=[])
    parser.add_argument("--apply", action="append", type=Path, default=[])
    parser.add_argument("--jobs", type=int, choices=range(1, 5))
    parser.add_argument("--clock", choices=CLOCKS)
    parser.add_argument("--all", action="store_true")
    args = parser.parse_args()
    if not re.fullmatch(r"forma_prod_\d+_\d+", args.db) or not args.container.startswith("supabase_db_"):
        parser.error("Sólo se admiten copias locales desechables")
    try:
        with args.log.open("a") as log:
            return run(args, log)
    except (OSError, ValueError, subprocess.SubprocessError, RuntimeError) as error:
        print(f"ERROR: {error}", file=sys.stderr)
        return 1
    finally:
        print(f"Full output: {label(args.log)}")
        if args.all:
            print(f"Total: {time.time()-args.start:.1f} s")


if __name__ == "__main__":
    sys.exit(main())
