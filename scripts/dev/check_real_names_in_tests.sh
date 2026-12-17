#!/usr/bin/env bash
# ¿Hay nombres de personas reales en las pruebas y fixtures?
#
# Lee en el momento, desde producción y por scripts/db/query.sh, los nombres de
# clientes, trabajadores, cuentas del ERP, contactos de WhatsApp e Instagram,
# terceros y titulares que muestran las cartolas, y los busca en test/,
# supabase/tests, integration_test y las pruebas de packages/ y services/.
# Una persona aparece cuando su nombre de pila va seguido de su primer apellido
# (con otros nombres de pila entremedio) o, como lo imprime el banco, con el
# apellido antes.
#
# Nunca imprime un nombre: sólo rutas y conteos. Los nombres viven en un
# archivo temporal que se borra al salir.
#
#   scripts/dev/check_real_names_in_tests.sh
#
# Sale con 0 si no hay ninguno, 1 si hay, 2 si no pudo leer producción.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT_DIR"

umask 077
names_file="$(mktemp "${TMPDIR:-/tmp}/vinabike-names.XXXXXX")"
cleanup() { rm -f "$names_file"; }
trap cleanup EXIT

read -r -d '' names_sql <<'SQL' || true
select distinct btrim(n.name) as name
  from (
    select c.name from public.customers c
    union all select w.contact_name from public.whatsapp_conversation_bindings w
    union all select m.contact_name from public.meta_conversation_bindings m
    union all select coalesce(e.first_name, '') || ' ' || coalesce(e.last_name, '') from public.employees e
    union all select u.full_name from public.users_profiles u
    union all select x.display_name from public.external_parties x
    union all select r.counterparty_observed from public.bank_statement_rows r
  ) n
 where n.name is not null and btrim(n.name) <> ''
SQL

if ! scripts/db/query.sh production --format csv --max-rows 0 --sql "$names_sql" \
  >"$names_file" 2>/dev/null; then
  echo "No se pudo leer producción (red o sesión de la base): la revisión quedó sin hacer." >&2
  exit 2
fi

python3 -I - "$ROOT_DIR" "$names_file" <<'PY'
import csv
import os
import re
import sys
import unicodedata

repo, names_csv = sys.argv[1:3]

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
}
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
    "javiera", "josefa",
}
SCOPES = ["test", "supabase/tests", "integration_test", "packages", "services"]
EXTS = (".dart", ".sql", ".ts", ".js", ".mjs", ".json", ".py", ".yaml", ".yml", ".csv", ".txt")
TOKEN = re.compile(r"[a-z]+")


def norm(text):
    text = unicodedata.normalize("NFKD", text)
    return "".join(ch for ch in text if not unicodedata.combining(ch)).lower()


def tokens_of(text):
    return [t for t in TOKEN.findall(norm(text)) if t not in CHANNEL]


raw = []
with open(names_csv, encoding="utf-8") as handle:
    for row in csv.reader(handle):
        if row and row[0] != "name":
            raw.append(row[0])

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
    if rest:
        people.add((tokens[0], rest[0]))


def count_line(tokens):
    found = 0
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


def in_scope(rel):
    if rel.startswith("packages/") or rel.startswith("services/"):
        return "/test/" in rel or "/tests/" in rel or "/fixtures/" in rel
    return True


hits = {}
for scope in SCOPES:
    for dirpath, dirnames, filenames in os.walk(os.path.join(repo, scope)):
        dirnames[:] = [d for d in dirnames if d not in ("node_modules", ".dart_tool", "build", ".git")]
        for filename in filenames:
            if not filename.endswith(EXTS):
                continue
            path = os.path.join(dirpath, filename)
            rel = os.path.relpath(path, repo)
            if not in_scope(rel):
                continue
            try:
                lines = open(path, encoding="utf-8").read().splitlines()
            except (UnicodeDecodeError, OSError):
                continue
            total = sum(count_line(tokens_of(line)) for line in lines)
            if total:
                hits[rel] = total

if not hits:
    print(f"Sin nombres reales en las pruebas ({len(people)} personas revisadas).")
    sys.exit(0)
for rel in sorted(hits):
    print(f"{hits[rel]:4d}  {rel}")
print(f"{len(hits)} archivo(s) con nombres de personas reales: cámbialos por inventados "
      "que conserven lo que prueba cada caso, y vuelve a correr esto.")
sys.exit(1)
PY
