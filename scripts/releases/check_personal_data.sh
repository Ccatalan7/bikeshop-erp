#!/usr/bin/env bash
# ¿Lleva lo que se va a subir el nombre, el teléfono, el correo o el RUT de una
# persona real? El repositorio es público y lo que se sube no se borra con otro
# commit.
#
# Los lee en el momento, desde producción y por scripts/db/query.sh: clientes,
# trabajadores, cuentas del ERP, contactos de WhatsApp e Instagram, terceros,
# titulares que muestran las cartolas y quienes dejaron una reseña en Google.
# Los busca en cada línea que se agrega frente a `main`, guardada o no, en
# cualquier archivo, y en los mensajes de los commits. Hasta el 2026-12-26
# miraba sólo nombres y sólo en las pruebas, y cinco veces uno llegó a un
# documento, un comentario o una migración.
#
# Una persona aparece cuando su nombre de pila va seguido de su primer apellido
# (con otros nombres de pila entremedio) o, como lo imprime el banco, con el
# apellido antes. Los datos del propio local no cuentan: son públicos.
#
# Nunca imprime un dato: sólo rutas y conteos. Lo que lee vive en un archivo
# temporal que se borra al salir.
#
#   scripts/releases/check_personal_data.sh           lo que cambia frente a origin/main
#   scripts/releases/check_personal_data.sh <commit>  lo que cambia desde ese commit
#   scripts/releases/check_personal_data.sh --tests   todas las pruebas y fixtures
#
# `gate_candidate.sh` lo corre antes de subir nada. Sale con 0 si no hay
# ninguno, 1 si hay, 2 si no pudo leer producción: la revisión queda pendiente,
# no aprobada.
set -euo pipefail

cd "$(git rev-parse --show-toplevel)"

mode="${1:-changes}"
base=""
if [[ "$mode" != '--tests' ]]; then
  if [[ "$mode" == 'changes' ]]; then
    base="$(git merge-base origin/main HEAD)"
  else
    base="$(git rev-parse --verify --quiet "$mode^{commit}")" || {
      echo 'Uso: check_personal_data.sh [<commit> | --tests]' >&2
      exit 64
    }
  fi
  mode='changes'
fi

umask 077
people_file="$(mktemp "${TMPDIR:-/tmp}/vinabike-people.XXXXXX")"
cleanup() { rm -f "$people_file"; }
trap cleanup EXIT

read -r -d '' people_sql <<'SQL' || true
select 'name' as kind, btrim(n.name) as value
  from (
    select c.name from public.customers c
    union all select w.contact_name from public.whatsapp_conversation_bindings w
    union all select m.contact_name from public.meta_conversation_bindings m
    union all select coalesce(e.first_name, '') || ' ' || coalesce(e.last_name, '') from public.employees e
    union all select u.full_name from public.users_profiles u
    union all select x.display_name from public.external_parties x
    union all select r.counterparty_observed from public.bank_statement_rows r
    union all select g.author_name from public.google_reviews g
  ) n
 where btrim(n.name) <> ''
union
select 'phone', p.phone
  from (
    select c.phone from public.customers c where c.name !~* '^(test|prueba)'
    union all select w.external_phone_number from public.whatsapp_conversation_bindings w
    union all select a.phone from public.customer_addresses a
    union all select o.customer_phone from public.online_orders o
    union all select unnest(array[e.phone, e.emergency_contact_phone]) from public.employees e
    union all select u.phone from public.users_profiles u
  ) p
 where p.phone ~ '[0-9]'
union
select 'email', m.email
  from (
    select c.email from public.customers c where c.name !~* '^(test|prueba)'
    union all select o.customer_email from public.online_orders o
    union all select e.email from public.employees e
    union all select u.email from public.users_profiles u
  ) m
 where m.email like '%_@_%'
union
select 'rut', r.rut
  from (select c.rut from public.customers c union all select e.rut from public.employees e) r
 where r.rut ~ '[0-9]'
union
select 'own', own.value
  from (select key, value from public.website_settings union all select key, value from public.company_settings) own
 where own.key ~ '(phone|whatsapp|mail|rut|tax_id)' and length(own.value) between 7 and 80
SQL

# `PERSONAL_DATA_CSV` es para las pruebas de este guion: una lista inventada.
if [[ -n "${PERSONAL_DATA_CSV:-}" ]]; then
  cat "$PERSONAL_DATA_CSV" >"$people_file"
elif ! scripts/db/query.sh production --format csv --max-rows 0 --sql "$people_sql" \
  >"$people_file" 2>/dev/null; then
  echo 'No se pudo leer producción (red o sesión de la base): los datos personales quedaron sin revisar.' >&2
  exit 2
fi

python3 -I - "$mode" "$base" "$people_file" <<'PY'
import csv
import re
import subprocess
import sys
import unicodedata

mode, base, people_csv = sys.argv[1:4]

# Palabras que no son parte del nombre de una persona.
CHANNEL = {"internet", "app", "traspaso", "transferencia", "de", "a", "del", "la", "las",
           "los", "y", "da", "do", "van", "von", "mc", "e"}
# Si aparece una de éstas, es una empresa o un marcador, no una persona.
BUSINESS = {
    "spa", "ltda", "limitada", "sa", "eirl", "comercial", "comercializadora", "bicicletas",
    "bicicleta", "bike", "bikes", "cycles", "cycle", "ciclo", "store", "tienda", "sport",
    "sports", "importadora", "distribuidora", "servicios", "taller", "test", "prueba",
    "cliente", "mostrador", "vinabike", "banco", "transbank", "google", "youtube", "pago",
    "compra", "venta", "empresa", "sociedad", "inversiones", "chile", "group", "shop",
    "market", "express", "center", "centro", "club", "mtb", "motos", "repuestos",
    "ingenieria", "constructora", "automotriz", "agencia", "hotel", "industrial", "imports",
    "mercado", "libre", "transportes", "cargo", "municipalidad", "registro", "jeep", "roja",
    "forever", "defensor", "ejemplo", "inventado", "inventada", "demo", "sin", "escala",
    "imperio", "bikers", "pernos", "gomas", "web", "gasfiteria", "libreria", "ferreteria",
    "bakery", "cafe", "servicio", "impuestos", "resolucion", "grafica", "chatarra", "oxford",
}
# El «fulano» de los ejemplos.
NOBODY = {("juan", "perez"), ("maria", "perez")}
# Nombres de pila frecuentes: un par «nombre + nombre» no hace a una persona.
GIVEN = {
    "maria", "jose", "juan", "pablo", "luis", "paz", "ignacio", "andrea", "antonia", "carlos",
    "francisco", "javier", "alberto", "andres", "eduardo", "esteban", "felipe", "fernanda",
    "francisca", "gabriel", "jesus", "manuel", "patricio", "pedro", "rodrigo", "sebastian",
    "tomas", "angel", "angelica", "isabel", "elena", "eugenia", "ines", "teresa", "cristina",
    "belen", "jorge", "miguel", "antonio", "enrique", "alejandro", "alejandra", "camila",
    "catalina", "valentina", "victoria", "constanza", "daniela", "nicolas", "matias",
    "benjamin", "agustin", "vicente", "martin", "joaquin", "cristobal", "diego", "santiago",
    "simon", "lucas", "emilio", "aurelio", "guillermo", "giovanni", "nicol", "ivan",
    "fernando", "alonso", "gonzalo", "hernan", "rafael", "ricardo", "roberto", "sergio",
    "claudio", "claudia", "carolina", "marcela", "lorena", "paula", "paola", "macarena",
    "javiera", "josefa", "angeles", "pilar", "carmen", "rosario",
}
EXTS = (".dart", ".sql", ".ts", ".js", ".mjs", ".json", ".py", ".yaml", ".yml", ".csv", ".txt")
TOKEN = re.compile(r"[a-z]+")


def norm(text):
    text = unicodedata.normalize("NFKD", text)
    return "".join(ch for ch in text if not unicodedata.combining(ch)).lower()


def tokens_of(text):
    return [t for t in TOKEN.findall(norm(text)) if t not in CHANNEL]


def digits_of(text):
    return re.sub(r"[^0-9]", "", text)


def rut_of(text):
    return re.sub(r"[^0-9K]", "", text.upper()).lstrip("0")


kinds = {"name": [], "phone": [], "email": [], "rut": [], "own": []}
with open(people_csv, encoding="utf-8") as handle:
    for row in csv.reader(handle):
        if len(row) == 2 and row[0] in kinds:
            kinds[row[0]].append(row[1])
raw = kinds["name"]


# «912345678», «999999999» o «921212124» es relleno, aunque un cliente lo tenga puesto.
def filler(number):
    return len(set(number[1:])) <= 3 or number[1:] in "0123456789012345678" or number[1:] in "98765432109876543210"


phones = {digits_of(p)[-9:] for p in kinds["phone"] if len(digits_of(p)) >= 9}
phones = {p for p in phones if not filler(p)} - {digits_of(o)[-9:] for o in kinds["own"]}
emails = {e.strip().lower() for e in kinds["email"]} - {o.strip().lower() for o in kinds["own"]}
ruts = {rut_of(r) for r in kinds["rut"] if len(rut_of(r)) >= 8 and not filler(rut_of(r))}
ruts -= {rut_of(o) for o in kinds["own"]}

given = set(GIVEN)
first_count, other_count = {}, {}
for name in raw:
    tokens = tokens_of(name)
    if len(tokens) >= 2:
        first_count[tokens[0]] = first_count.get(tokens[0], 0) + 1
        for other in tokens[1:]:
            other_count[other] = other_count.get(other, 0) + 1
for token, count in first_count.items():
    if count >= 2 and count >= other_count.get(token, 0):
        given.add(token)

# (nombre de pila, primer apellido) de cada persona.
people = set()
for name in raw:
    tokens = tokens_of(name)
    if not 2 <= len(tokens) <= 6 or any(t in BUSINESS or len(t) < 3 for t in tokens):
        continue
    rest = tokens[1:]
    while rest and rest[0] in given:
        rest = rest[1:]
    if rest and (tokens[0], rest[0]) not in NOBODY:
        people.add((tokens[0], rest[0]))


PHONE = re.compile(r"(?<![\w.,$/-])\+?(?:56[ .-]?)?9(?:[ .-]?\d){8}(?![\w-])")
# Sin el 9, como se escribe al buscar: «8000 1234».
SHORT_PHONE = re.compile(r"(?<![\w.,$/+-])(?<!\d )\d{4}[ .-]?\d{4}(?![\w-])")
EMAIL = re.compile(r"[a-z0-9._%+-]+@[a-z0-9-]+(?:\.[a-z0-9-]+)+")
RUT = re.compile(r"(?<![\w.$-])\d{1,2}(?:\.\d{3}\.\d{3}|\d{6})-[\dkK](?!\w)")


def count_line(line):
    found = sum(digits_of(m)[-9:] in phones for m in PHONE.findall(line))
    found += sum("9" + digits_of(m) in phones for m in SHORT_PHONE.findall(line))
    found += sum(m in emails for m in EMAIL.findall(line.lower()))
    found += sum(rut_of(m) in ruts for m in RUT.findall(line))
    tokens = tokens_of(line)
    for i, a in enumerate(tokens):
        j = i + 1
        while j < len(tokens):
            if (a, tokens[j]) in people:
                found += 1
            if tokens[j] not in given or j - i >= 3:
                break
            j += 1
        for k in (i + 1, i + 2):
            if k < len(tokens) and (tokens[k], a) in people:
                found += 1
    return found


def git(*args):
    result = subprocess.run(["git", "-c", "core.quotepath=false", *args],
                            capture_output=True, check=True)
    return result.stdout.decode("utf-8", "replace")


def read(rel):
    try:
        with open(rel, encoding="utf-8") as handle:
            return handle.read().splitlines()
    except (UnicodeDecodeError, OSError):
        return []


def in_tests(rel):
    if rel.startswith(("packages/", "services/")):
        return any(part in rel for part in ("/test/", "/tests/", "/fixtures/"))
    return rel.startswith(("test/", "supabase/tests/", "integration_test/"))


def lines_of_tests():
    for rel in git("ls-files", "--cached", "--others", "--exclude-standard").splitlines():
        if in_tests(rel) and rel.endswith(EXTS):
            for line in read(rel):
                yield rel, line


def added_lines():
    rel, before = None, ""
    for line in git("diff", "--unified=0", "--no-color", "--no-ext-diff", base, "--").splitlines():
        if line.startswith("+++ ") and before.startswith("--- "):
            rel = line[6:] if line.startswith("+++ b/") else None
        elif line.startswith("+") and rel:
            yield rel, line[1:]
        before = line
    for rel in git("ls-files", "--others", "--exclude-standard").splitlines():
        for line in read(rel):
            yield rel, line
    for sha in git("rev-list", f"{base}..HEAD").splitlines():
        for line in git("log", "-1", "--format=%B", sha).splitlines():
            yield f"mensaje del commit {sha[:9]}", line


tests = mode == "--tests"
hits = {}
for rel, line in lines_of_tests() if tests else added_lines():
    found = count_line(line)
    if found:
        hits[rel] = hits.get(rel, 0) + found

where = "las pruebas" if tests else "lo que cambia"
if not hits:
    print(f"Sin datos personales en {where} ({len(people)} nombres, {len(phones)} teléfonos, "
          f"{len(emails)} correos y {len(ruts)} RUT revisados).")
    sys.exit(0)
for rel in sorted(hits):
    print(f"{hits[rel]:4d}  {rel}", file=sys.stderr)
print(f"{len(hits)} lugar(es) con el nombre, el teléfono, el correo o el RUT de una persona real: "
      "cámbialos por inventados que no estén en la base.", file=sys.stderr)
sys.exit(1)
PY
