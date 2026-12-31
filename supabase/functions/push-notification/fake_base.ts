/**
 * Sólo para las pruebas: una base que contesta por tabla y anota qué le piden.
 * Con [together] no contesta a nadie hasta que le hayan pedido esas tantas
 * cosas: si se piden una después de otra, la prueba no termina.
 */
export function fakeBase(
  answers: Record<string, { data?: unknown; error?: unknown }>,
  together = 1,
) {
  const asked: { table: string; filters: string[] }[] = [];
  let open = () => {};
  const all = new Promise<void>((resolve) => open = resolve);
  return {
    asked,
    from(table: string) {
      const read = { table, filters: [] as string[] };
      asked.push(read);
      if (asked.length >= together) open();
      const note = (...said: unknown[]) => {
        read.filters.push(said.join(" "));
        return query;
      };
      const query = {
        select: () => query,
        eq: note,
        gte: note,
        or: note,
        not: note,
        order: () => query,
        limit: () => query,
        maybeSingle: () => query,
        then: (done: (value: unknown) => unknown) =>
          all.then(() =>
            done({
              data: answers[table]?.data ?? null,
              error: answers[table]?.error ?? null,
            })
          ),
      };
      return query;
    },
  };
}
