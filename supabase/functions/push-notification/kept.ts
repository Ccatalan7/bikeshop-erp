/**
 * Lo que se pide una vez y sirve para muchos avisos. La llave con que Google
 * deja entrar a Firebase dura una hora y se pedía en cada aviso (2026-12-31).
 *
 * Quien llega mientras se pide espera la misma, y la que falló no queda.
 */
export interface Kept<T> {
  get(): Promise<T>;
  /** Dejó de servir antes de su hora: la próxima se pide de nuevo. */
  forget(): void;
}

export function keep<T>(
  ask: () => Promise<{ value: T; until: number }>,
  now: () => number = Date.now,
): Kept<T> {
  let kept: { value: Promise<T>; until: () => number } | null = null;
  return {
    get() {
      if (kept && now() < kept.until()) return kept.value;
      // Mientras no llega, se comparte.
      let until = Infinity;
      const asked = {
        value: ask().then((answer) => {
          until = answer.until;
          return answer.value;
        }),
        until: () => until,
      };
      kept = asked;
      asked.value.catch(() => {
        if (kept === asked) kept = null;
      });
      return asked.value;
    },
    forget() {
      kept = null;
    },
  };
}
