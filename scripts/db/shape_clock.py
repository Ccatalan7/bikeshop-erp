"""Session wall clocks for all three passes of test_production_shape.sh.

Only the disposable, prepared local shape is streamed into a sibling server.
Nothing is installed on the host or in the running Supabase container. No
network, ports, volumes or credentials are shared. TCP loopback is available
inside the sibling for pgTAP cases which open their own second connection.
"""

from contextlib import contextmanager
from pathlib import Path
import re
import shutil
import subprocess


# Explicitly copy role attributes and memberships only. Never copy passwords,
# secrets or settings such as app.settings.* from the development server.
_ROLES = """
select format('create role %I %s %s %s %s %s %s %s;', rolname,
    case when rolsuper then 'superuser' else 'nosuperuser' end,
    case when rolinherit then 'inherit' else 'noinherit' end,
    case when rolcreaterole then 'createrole' else 'nocreaterole' end,
    case when rolcreatedb then 'createdb' else 'nocreatedb' end,
    case when rolcanlogin then 'login' else 'nologin' end,
    case when rolreplication then 'replication' else 'noreplication' end,
    case when rolbypassrls then 'bypassrls' else 'nobypassrls' end)
from pg_roles where rolname !~ '^pg_' and rolname <> 'supabase_admin';
select format('grant %I to %I with admin %s, inherit %s, set %s granted by %I;',
    r.rolname, u.rolname, g.admin_option::text, g.inherit_option::text, g.set_option::text, a.rolname)
from pg_auth_members g
join pg_roles r on r.oid = g.roleid
join pg_roles u on u.oid = g.member
join pg_roles a on a.oid = g.grantor
where u.rolname !~ '^pg_' order by g.oid;
"""

# Both instants use PostgreSQL's Chilean calendar and time zone rules.
_CLOCKS = """
with local_day as (select (now() at time zone 'America/Santiago')::date as d)
select extract(epoch from ((day + time '21:30') at time zone 'America/Santiago'))::bigint
from local_day, lateral (values (1, d), (2, (date_trunc('month', d)
     + interval '1 month' - interval '1 day')::date)) target(n,day) order by n
"""


def _run(*args, data=None):
    result = subprocess.run(args, input=data, capture_output=True)
    if result.returncode:
        # A command line, a SQL statement or a DETAIL could contain private
        # values. Only include a short diagnostic from the failing tool.
        lines = result.stderr.decode(errors="replace").splitlines()
        message = next((line for line in lines if re.search(r'\b(ERROR|FATAL|PANIC):', line)),
                       lines[0] if lines else "Sin diagnóstico")
        message = re.sub(r"(?i)(password|secret|token|key).*$", "[omitido]", message)
        raise ValueError(f"Reloj local, docker {args[1]} ({result.returncode}): {message[:200]}")
    return result.stdout


def _psql(container, db, user="postgres"):
    return ["docker", "exec", "-i", container, "psql", "-U", user, "-d", db,
            "-X", "-qAt", "-v", "ON_ERROR_STOP=1"]


def _prepare(source, db, target):
    client = _psql(source, db)
    admin = _psql(target, "postgres", "supabase_admin")
    _run("docker", "exec", target, "sh", "-ec",
         'for tool in initdb pg_ctl cc psql createdb dropdb; do '
         'command -v "$tool" || { echo "Falta $tool en la imagen local" >&2; exit 1; }; done')
    _run("docker", "exec", target, "initdb", "-U", "supabase_admin",
         "--auth-local=trust", "--auth-host=scram-sha-256", "--encoding=UTF8",
         "--no-sync", "--no-instructions")
    _run("docker", "exec", "-i", target, "cc", "-shared", "-fPIC", "-O2",
         "-x", "c", "-o", "/tmp/shape_clock.so", "-",
         data=Path(__file__).with_suffix(".c").read_bytes())
    _start(target)
    roles = _run(*client, "-c", _ROLES)
    _run(*admin, data=roles + b"alter role postgres password 'postgres';\n")
    # The local scratch database already includes stubs, reference data,
    # permissions and pending migrations. Restore that exact database once.
    command = ["docker", "exec", source, "pg_dump", "-U", "postgres", "-d", db,
               "--create", "--no-tablespaces", "--no-publications", "--no-subscriptions"]
    with subprocess.Popen(command, stdout=subprocess.PIPE) as dump:
        try:
            restored = subprocess.run(admin, stdin=dump.stdout, stdout=subprocess.DEVNULL,
                                      stderr=subprocess.PIPE)
            if restored.returncode:
                diagnostic = re.search(rb"^(?:psql:.*?: )?(ERROR|FATAL|PANIC):.*$",
                                       restored.stderr, re.M)
                error = diagnostic[0].decode(errors="replace") if diagnostic else "psql"
                raise ValueError(f"No se pudo restaurar la base de pruebas de reloj: {error[:200]}")
        finally:
            dump.stdout.close()
        if dump.wait():
            raise ValueError(f"Falló la copia de {db} para los relojes.")
    # Supabase grants these fixture capabilities through supautils, outside
    # pg_dump. Prove them on the disposable source before reproducing them
    # in the isolated cluster. Keep postgres a regular, non-superuser role.
    _run(*client, "-c", "begin; set local session_replication_role=replica; rollback;")
    _run(*client, "-c", "begin; create extension if not exists dblink schema public; rollback;")
    _run(*_psql(target, db, "supabase_admin"), "-c",
         "grant set on parameter session_replication_role to postgres; "
         "create extension if not exists dblink schema public;")
    # dblink refuses trust for a non-superuser even if given a password.
    tcp = _psql(target, db)
    tcp[2:2] = ["-e", "PGPASSWORD=postgres"]
    if _run(*tcp, "-h", "127.0.0.1", "-c", "show is_superuser").strip() != b"off":
        raise ValueError("La prueba de dblink exige un postgres sin superusuario.")
    epochs = _run(*admin, "-c", _CLOCKS).decode().splitlines()
    if len(epochs) != 2 or not all(t.isdigit() for t in epochs):
        raise ValueError("No se pudo determinar el calendario de Chile.")
    return dict(zip(("noche", "fin-de-mes"), epochs))


def _start(target, epoch=None):
    env = [] if epoch is None else [
        "-e", f"SHAPE_TEST_EPOCH={epoch}", "-e", "LD_PRELOAD=/tmp/shape_clock.so"]
    _run("docker", "exec", *env, target, "pg_ctl", "-l", "/tmp/postgres.log",
         "-o", "-c listen_addresses=127.0.0.1 -c timezone=UTC -F", "-w", "start")


@contextmanager
def clock_server(container, source_db):
    """Yield set_clock(name) returning the container id until the next call."""
    if not re.fullmatch(r"forma_prod_[0-9]+_[0-9]+", source_db):
        raise ValueError("Sólo se puede copiar una base desechable del corredor.")
    if shutil.which("docker") is None:
        raise ValueError("Falta Docker para el reloj de pruebas local.")
    image = _run("docker", "inspect", "-f", "{{.Image}}", container).decode().strip()
    target = _run("docker", "run", "--detach", "--rm", "--init", "--pull=never",
                  "--network=none", "--user=postgres", "-e", "PGDATA=/tmp/shape_db",
                  "--entrypoint=/bin/sleep", image, "infinity").decode().strip()
    try:
        epochs = _prepare(container, source_db, target)

        current = "actual"

        def set_clock(name):
            nonlocal current
            if name == current:
                return target
            epoch = epochs.get(name)
            if epoch is None and name != "actual":
                raise ValueError(f"Reloj de pruebas desconocido: {name}")
            _run("docker", "exec", target, "pg_ctl", "-w", "stop")
            _start(target, epoch)
            current = name
            if name == "actual":
                return target
            # A timezone setting alone cannot move an instant in functions
            # using AT TIME ZONE. Check both the instant and the Chilean day.
            verify = f"""
            select bool_and(t >= to_timestamp({epoch})
                and t < to_timestamp({epoch}) + interval '1 minute'
                and to_char(t at time zone 'America/Santiago','HH24:MI')='21:30')
            from unnest(array[now(), current_timestamp, clock_timestamp(),
                              statement_timestamp()]) t;
            """
            if _run(*_psql(target, source_db), "-c", verify).strip() != b"t":
                raise ValueError(f"PostgreSQL no adoptó el reloj {name}.")
            return target

        yield set_clock
    finally:
        subprocess.run(["docker", "stop", "-t", "3", target],
                       stdout=subprocess.DEVNULL, check=True)


@contextmanager
def clock_copy(container, source_db, clock):
    """Single-clock variant. A full run reuses clock_server for both passes."""
    with clock_server(container, source_db) as set_clock:
        yield set_clock(clock)
