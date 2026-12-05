#!/usr/bin/env python3
"""Arma el archivo de datos del informe «Viñabike en Google».

Junta las partes que salen de la base (scripts/knowledge/informe_google.sql)
con las que se leen a mano en las consolas (consolas, embudo y negocio) y las
compara con el archivo anterior, para que una medida que desaparece o cambia de
nombre no deje una cifra de la página en «—» sin que nadie lo note.

    python3 scripts/knowledge/armar_informe_google.py --manual lecturas.json

`lecturas.json` trae {"consolas": [...], "embudo": [...], "negocio": [...]}
con las filas del archivo anterior y sus valores nuevos. Cada archivo armado
queda en `.tmp/informe-google/` (fuera de git) y el más nuevo de ahí es el
«anterior» de la próxima vez; `--anterior` y `--salida` cambian eso. Sale con 1
si falta una parte o una fila no tiene su forma; las diferencias con el
anterior sólo se avisan. Procedimiento:
docs/wiki/sitio-web/fuentes/consolas-google.md, «El informe cada dos días».
"""

from __future__ import annotations

import argparse
import datetime as dt
import json
import subprocess
import sys
from pathlib import Path
from zoneinfo import ZoneInfo

REPO = Path(__file__).resolve().parents[2]
SQL = REPO / "scripts/knowledge/informe_google.sql"
CARPETA = REPO / ".tmp/informe-google"
DE_LA_BASE = ["ventanas", "meses", "semanas", "indexacion", "visitas", "familias",
              "busquedas", "paginas", "cobertura", "destacadas", "pedidos"]
A_MANO = {"consolas": ("medida", "nombre", "valor", "fuente"),
          "embudo": ("paso", "nombre", "personas", "veces"),
          "negocio": ("medida", "nombre", "valor", "fuente")}
CLAVE = {"consolas": "medida", "negocio": "medida", "embudo": "paso"}


def leer_base() -> dict:
    corrida = subprocess.run(
        [str(REPO / "scripts/db/query.sh"), "production", "--format", "json", "--file", str(SQL)],
        cwd=REPO, capture_output=True, text=True,
    )
    if corrida.returncode != 0:
        detalle = "\n".join(l for l in corrida.stderr.splitlines() if not l.startswith("NOTICE"))
        raise SystemExit(f"La consulta del informe falló:\n{detalle.strip()[:1500]}")
    salida = corrida.stdout
    filas = json.loads(salida[salida.index("["):])
    doc = filas[0]["doc"]
    return json.loads(doc) if isinstance(doc, str) else doc


def main() -> int:
    args = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    args.add_argument("--manual", required=True, type=Path)
    args.add_argument("--anterior", type=Path)
    args.add_argument("--salida", type=Path)
    opciones = args.parse_args()
    CARPETA.mkdir(parents=True, exist_ok=True)
    hoy = dt.datetime.now(ZoneInfo("America/Santiago")).strftime("%Y-%m-%d")
    if opciones.salida is None:
        opciones.salida = CARPETA / f"vinabike-google-{hoy}.json"
    if opciones.anterior is None:
        previos = sorted(p for p in CARPETA.glob("vinabike-google-*.json") if p.resolve() != opciones.salida.resolve())
        opciones.anterior = previos[-1] if previos else None

    base = leer_base()
    manual = json.loads(opciones.manual.read_text(encoding="utf-8"))
    anterior = json.loads(opciones.anterior.read_text(encoding="utf-8")) if opciones.anterior else {}

    errores: list[str] = []
    avisos: list[str] = []
    for parte in DE_LA_BASE:
        if not isinstance(base.get(parte), list) or not base[parte]:
            errores.append(f"la base no trajo «{parte}»")
    for parte, campos in A_MANO.items():
        filas = manual.get(parte)
        if not isinstance(filas, list) or not filas:
            errores.append(f"falta «{parte}» en {opciones.manual.name}")
            continue
        for fila in filas:
            faltan = [c for c in campos if c not in fila]
            if faltan:
                errores.append(f"«{parte}»: la fila {fila.get(CLAVE[parte])} no trae {', '.join(faltan)}")
    for parte in list(DE_LA_BASE) + list(A_MANO):
        viejas = anterior.get(parte)
        nuevas = base.get(parte) if parte in base else manual.get(parte)
        if not isinstance(viejas, list) or not isinstance(nuevas, list) or not viejas or not nuevas:
            continue
        if parte in CLAVE:
            antes = {str(f.get(CLAVE[parte])) for f in viejas}
            ahora = {str(f.get(CLAVE[parte])) for f in nuevas}
            if antes - ahora:
                avisos.append(f"«{parte}» ya no trae: {', '.join(sorted(antes - ahora))}")
            if ahora - antes:
                avisos.append(f"«{parte}» trae nuevas: {', '.join(sorted(ahora - antes))}")
        elif set(viejas[0]) != set(nuevas[0]):
            avisos.append(f"«{parte}» cambió de columnas: {sorted(set(viejas[0]) ^ set(nuevas[0]))}")
    if errores:
        print("No se armó el archivo:\n- " + "\n- ".join(errores), file=sys.stderr)
        return 1

    archivo = {"generado": dt.datetime.now(dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")}
    archivo.update({parte: base[parte] for parte in DE_LA_BASE})
    archivo.update({parte: manual[parte] for parte in A_MANO})
    opciones.salida.write_text(json.dumps(archivo, ensure_ascii=False, indent=1) + "\n", encoding="utf-8")

    ahora = next(f for f in base["ventanas"] if f["periodo"] == "ahora")
    semana = base["destacadas"][0]
    print(f"Listo: {opciones.salida} ({opciones.salida.stat().st_size} bytes)")
    print(f"4 semanas {ahora['desde']} → {ahora['hasta']}: {ahora['clics']} clics, {ahora['vistas']} apariciones, "
          f"puesto {ahora['posicion']}, {ahora['visitas_chile']} visitas desde Chile")
    print(f"7 días {semana['desde']} → {semana['hasta']}: {semana['clics']} clics ({semana['clics_antes']} la semana "
          f"anterior), {semana['vistas']} apariciones ({semana['vistas_antes']})")
    for aviso in avisos:
        print(f"Ojo: {aviso}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
