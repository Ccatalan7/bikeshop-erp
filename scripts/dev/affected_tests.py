#!/usr/bin/env python3
"""Las pruebas de Flutter que alcanza un cambio, sin correr la suite completa.

    python3 scripts/dev/affected_tests.py [--base origin/main] [--list]

Entran las que nombran un archivo cambiado, las que nombran a quien lo usa y las que
leen `lib` entero. Mirar sólo el primer grupo dejó pasar una falla hasta GitHub el
2026-12-22: la prueba de una ficha nombraba la ficha, y el cambio estaba en la función
que escribe sus milímetros. La suite completa corre en GitHub
(`scripts/releases/gate_candidate.sh`), nunca en el Mac.
"""
import argparse
import os
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
# Lo que usan todos no señala a nadie: con él entraría la suite completa.
SHARED_BY = 25
IMPORT = re.compile(r"^(?:import|export|part) '([^']+)'", re.M)


def lines(*args):
    out = subprocess.run(args, capture_output=True, text=True, check=True).stdout
    return [line for line in out.split("\n") if line]


def dart_files(folder, ending=".dart"):
    for path, _, files in os.walk(folder):
        for name in files:
            if name.endswith(ending):
                full = os.path.join(path, name)
                with open(full, encoding="utf-8") as file:
                    yield full, file.read()


def imports(path, text):
    for target in IMPORT.findall(text):
        if target.startswith("package:vinabike_erp/"):
            yield "lib/" + target[len("package:vinabike_erp/"):]
        elif not target.startswith(("package:", "dart:")):
            yield os.path.normpath(os.path.join(os.path.dirname(path), target))


def affected(base):
    changed = {
        path
        for path in lines("git", "diff", "--name-only", "--no-renames", base, "--")
        + lines("git", "ls-files", "--others", "--exclude-standard")
        if path.endswith(".dart")
    }
    users = {}
    for path, text in dart_files("lib"):
        for target in imports(path, text):
            users.setdefault(target, set()).add(path)
    reached = {path for path in changed if path.startswith("lib/")}
    for path in list(reached):
        if len(users.get(path, ())) <= SHARED_BY:
            reached |= users.get(path, set())
    names = {os.path.basename(path) for path in reached}
    # Una ayuda de `test/support` alcanza a las que la nombran.
    names |= {os.path.basename(path) for path in changed if path.startswith("test/")}
    return sorted(
        path
        for path, text in dart_files("test", "_test.dart")
        if path in changed
        or re.search(r"Directory\(['\"]lib['\"]\)", text)
        or any(name in text for name in names)
    )


def main():
    options = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    options.add_argument("--base", default="origin/main")
    options.add_argument("--list", action="store_true", help="sólo decir cuáles")
    asked = options.parse_args()
    os.chdir(ROOT)
    tests = affected(asked.base)
    if asked.list:
        print("\n".join(tests))
        return 0
    # Con una lista vacía, `flutter test` corre la suite completa.
    if not tests:
        print("Ninguna prueba alcanzada.")
        return 0
    print(f"{len(tests)} archivos de prueba", flush=True)
    done = subprocess.run(
        [".fvm/flutter_sdk/bin/flutter", "test", "--no-pub", "-r", "failures-only"] + tests,
        capture_output=True,
        text=True,
    )
    output = done.stdout + done.stderr
    for line in output.split("\n"):
        if line.rstrip().endswith("[E]"):
            print(line.replace(ROOT + "/", ""))
    if done.returncode:
        log = os.path.join(os.environ.get("TMPDIR", "/tmp"), "affected_tests.log")
        with open(log, "w", encoding="utf-8") as file:
            file.write(output)
        print("FALLARON. El detalle:", log)
    else:
        print("PASARON:", output.strip().split("\n")[-1][-120:])
    return done.returncode


if __name__ == "__main__":
    sys.exit(main())
