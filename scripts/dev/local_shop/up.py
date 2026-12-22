#!/usr/bin/env python3
"""Un taller inventado sobre la estructura real de producción, para ver el ERP.

  up.py up [--seed archivo.sql] [migración.sql …]   crea la base y su servicio REST
  up.py serve                                       sólo el servicio, con la base que ya está
  up.py down                                        los apaga y borra

Clona `forma_prod_plantilla` (la deja scripts/db/test_production_shape.sh), le
aplica las migraciones que todavía no están en producción y carga la semilla.
La sesión queda en .tmp/local_shop/ y la usa drive.cjs. Sólo toca el Docker
local: aquí no hay ninguna credencial de producción.
Guía: docs/development/WEB_PREVIEW.md, «Ver una pantalla con las funciones reales».
"""
import argparse, base64, contextlib, hashlib, hmac, json, os, secrets, subprocess, sys, time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
OUT = ROOT / '.tmp/local_shop'
DB, REST, PORT = 'local_shop', 'local_shop_rest', 54399
PG, REST_BASE, NETWORK = 'supabase_db_bikeshop-erp', 'supabase_rest_bikeshop-erp', 'supabase_network_bikeshop-erp'
USER = 'a1750000-0000-4000-8000-000000000011'


def run(*cmd, feed=None):
    done = subprocess.run(cmd, input=feed, capture_output=True, text=True)
    if done.returncode:
        sys.exit(f'{" ".join(cmd[:4])}: {(done.stderr or done.stdout)[-900:]}')
    return done.stdout


def sql(text, database=DB):
    return run('docker', 'exec', '-i', PG, 'psql', '-U', 'postgres', '-d', database, '-X', '-q', '-At', '-v', 'ON_ERROR_STOP=1', feed=text)


@contextlib.contextmanager
def template_turn():
    # El mismo turno que piden las pruebas de base (take_template_lock): con
    # varias sesiones, la plantilla se rehace a cada rato y a medias no sirve.
    common = run('git', '-C', str(ROOT), 'rev-parse', '--path-format=absolute', '--git-common-dir').strip()
    lock = Path(common) / 'vinabike-shape-template.lock'
    waited = 0
    while True:
        try:
            lock.mkdir()
            break
        except FileExistsError:
            if waited % 60 == 0:
                print('esperando el turno de la plantilla…', flush=True)
            time.sleep(2)
            waited += 2
    (lock / 'pid').write_text(str(os.getpid()))
    try:
        yield
    finally:
        (lock / 'pid').unlink(missing_ok=True)
        lock.rmdir()


def stop():
    subprocess.run(['docker', 'stop', REST], capture_output=True)
    subprocess.run(['docker', 'container', 'prune', '-f', '--filter', 'label=local-shop=1'], capture_output=True)


def down():
    stop()
    run('docker', 'exec', PG, 'dropdb', '-U', 'postgres', '--if-exists', '--force', DB)


def up(seed, migrations):
    down()
    with template_turn():
        # El sello se escribe al final. Copiarla sin él deja una base sin tablas,
        # que en la pantalla parece un inicio de sesión fallido.
        stamp = sql("select coalesce(shobj_description(oid, 'pg_database'), '') from pg_database where datname = 'forma_prod_plantilla'", 'postgres').strip()
        if not stamp:
            sys.exit('No hay plantilla terminada. La deja: scripts/db/test_production_shape.sh --reuse <una prueba>')
        print('plantilla', stamp.split(' runner=')[0])
        run('docker', 'exec', PG, 'createdb', '-U', 'postgres', '-T', 'forma_prod_plantilla', DB)
    for path in migrations:
        sql(Path(path).read_text())
        print('aplicada', Path(path).name)
    sql(Path(seed).read_text())
    serve()


def serve():
    stop()
    OUT.mkdir(parents=True, exist_ok=True)
    secret = secrets.token_hex(32)
    env = json.loads(run('docker', 'inspect', '-f', '{{json .Config.Env}}', REST_BASE))
    uri = next(e for e in env if e.startswith('PGRST_DB_URI=')).split('=', 1)[1].rsplit('/', 1)[0] + '/' + DB
    image = run('docker', 'inspect', '-f', '{{.Config.Image}}', REST_BASE).strip()
    settings = OUT / 'rest.env'
    settings.touch(mode=0o600)
    # Sólo `public`: producción no tiene `graphql_public` y PostgREST no parte.
    settings.write_text(f'PGRST_DB_URI={uri}\nPGRST_JWT_SECRET={secret}\nPGRST_DB_SCHEMAS=public\n'
                        'PGRST_DB_EXTRA_SEARCH_PATH=public,extensions\nPGRST_DB_MAX_ROWS=1000\nPGRST_DB_ANON_ROLE=anon\n')
    run('docker', 'run', '-d', '--name', REST, '--label', 'local-shop=1', '--network', NETWORK,
        '--env-file', str(settings), '-p', f'127.0.0.1:{PORT}:3000', image)

    b64 = lambda raw: base64.urlsafe_b64encode(raw).rstrip(b'=').decode()
    now = int(time.time())
    email = 'daniela@example.invalid'
    claims = {'sub': USER, 'role': 'authenticated', 'aud': 'authenticated', 'email': email, 'iat': now, 'exp': now + 6 * 3600}
    body = b64(b'{"alg":"HS256","typ":"JWT"}') + '.' + b64(json.dumps(claims).encode())
    token = body + '.' + b64(hmac.new(secret.encode(), body.encode(), hashlib.sha256).digest())
    user = {'id': USER, 'aud': 'authenticated', 'role': 'authenticated', 'email': email, 'phone': '', 'identities': [],
            'email_confirmed_at': '2026-01-01T00:00:00Z', 'app_metadata': {'provider': 'email', 'providers': ['email']},
            'user_metadata': {'full_name': 'Daniela Prueba'}, 'created_at': '2026-01-01T00:00:00Z',
            'updated_at': '2026-01-01T00:00:00Z', 'is_anonymous': False}
    session = OUT / 'session.json'
    session.touch(mode=0o600)
    session.write_text(json.dumps({'access_token': token, 'refresh_token': 'local', 'token_type': 'bearer',
                                   'expires_in': 21600, 'expires_at': now + 6 * 3600, 'user': user}))
    print('listo: node scripts/dev/local_shop/drive.cjs')


if __name__ == '__main__':
    args = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    args.add_argument('action', choices=['up', 'serve', 'down'])
    args.add_argument('migrations', nargs='*')
    args.add_argument('--seed', default=str(Path(__file__).with_name('seed.sql')))
    chosen = args.parse_args()
    if chosen.action == 'up':
        up(chosen.seed, chosen.migrations)
    else:
        {'serve': serve, 'down': down}[chosen.action]()
