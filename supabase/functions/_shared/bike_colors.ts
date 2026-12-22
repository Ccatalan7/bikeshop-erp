/// Los colores con que se anota una bici: los de la paleta del formulario
/// (`lib/modules/bikeshop/config/bike_colors.dart`), con los mismos nombres y en el
/// mismo orden. `test/unit/bike_colors_test.dart` comprueba que no se separen.
export const bikeColors = [
  "Negro",
  "Grafito",
  "Gris",
  "Plateado",
  "Blanco",
  "Crema",
  "Café",
  "Rojo",
  "Burdeo",
  "Naranjo",
  "Mostaza",
  "Amarillo",
  "Dorado",
  "Bronce",
  "Rosado",
  "Fucsia",
  "Morado",
  "Lila",
  "Azul marino",
  "Azul",
  "Azul eléctrico",
  "Celeste",
  "Calipso",
  "Verde agua",
  "Verde limón",
  "Verde",
  "Verde oscuro",
  "Verde oliva",
] as const;

const MOST = 4;
const fold = (text: string) => text.normalize("NFKD").replace(/\p{M}/gu, "").toLowerCase();
/// El nombre más largo primero: «azul marino» no es «azul».
const names = [...bikeColors].sort((a, b) => b.length - a.length);
const named = new RegExp(`(?<![a-z])(${names.map(fold).join("|")})(?![a-z])`, "gu");

/// «rojo / negro» → «Rojo y negro». Null si no nombra ninguno de la paleta.
export function bikeColorText(text: string): string | null {
  const found = [
    ...new Set(
      [...fold(text).matchAll(named)].map(([name]) => names.find((color) => fold(color) === name)!),
    ),
  ].slice(0, MOST);
  if (!found.length) return null;
  const [first, ...rest] = found;
  const last = rest.pop()?.toLowerCase();
  return [first, ...rest.map((color) => color.toLowerCase())].join(", ") +
    (last ? ` y ${last}` : "");
}
