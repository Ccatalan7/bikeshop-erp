// El horario de atención fuera del ERP: cómo se lee y se escribe en cada lugar
// (20261225090000). La semana va igual que en la base: día ISO ("1" lunes …
// "7" domingo) → tramos ["10:30", "19:00"]; un día sin tramos está cerrado.

export type Span = [string, string];
export type Week = Record<string, Span[]>;
export type ShopDay = { day: string; closed: boolean };
type Json = Record<string, unknown>;

const isoDays = ["1", "2", "3", "4", "5", "6", "7"];
const profileDays = [
  "SUNDAY",
  "MONDAY",
  "TUESDAY",
  "WEDNESDAY",
  "THURSDAY",
  "FRIDAY",
  "SATURDAY",
];
const facebookDays = ["mon", "tue", "wed", "thu", "fri", "sat", "sun"];
const dayWords = ["Lunes", "Martes", "Miércoles", "Jueves", "Viernes", "Sábado", "Domingo"];

export function emptyWeek(): Week {
  return Object.fromEntries(isoDays.map((day) => [day, []]));
}

/** Dos semanas dicen lo mismo en los días que nombra la primera. */
export function sameHours(said: Week, erp: Week): boolean {
  return Object.keys(said).every((day) =>
    JSON.stringify(sorted(said[day])) === JSON.stringify(sorted(erp[day] ?? []))
  );
}

function sorted(spans: Span[]): Span[] {
  return [...spans].sort((a, b) => a[0].localeCompare(b[0]));
}

function clock(hours: number, minutes: number): string | null {
  if (!Number.isInteger(hours) || !Number.isInteger(minutes)) return null;
  if (hours < 0 || hours > 23 || minutes < 0 || minutes > 59) return null;
  return `${String(hours).padStart(2, "0")}:${String(minutes).padStart(2, "0")}`;
}

function isoDay(sundayFirst: number): string {
  return String(sundayFirst === 0 ? 7 : sundayFirst);
}

// ── Google ──────────────────────────────────────────────────────────────────

/** `opening_hours` de Places. Null si no trae un horario que se entienda. */
export function weekFromPlaces(openingHours: unknown): Week | null {
  const periods = (openingHours as Json | null)?.periods;
  if (!Array.isArray(periods)) return null;
  const week = emptyWeek();
  for (const period of periods as Json[]) {
    const open = period?.open as Json | undefined;
    const close = period?.close as Json | undefined;
    const opens = placesTime(open?.time);
    const closes = placesTime(close?.time);
    const day = Number(open?.day);
    if (!opens || !closes || !Number.isInteger(day) || day < 0 || day > 6) return null;
    week[isoDay(day)].push([opens, closes]);
  }
  return week;
}

function placesTime(raw: unknown): string | null {
  const digits = String(raw ?? "");
  if (!/^\d{4}$/.test(digits)) return null;
  return clock(Number(digits.slice(0, 2)), Number(digits.slice(2)));
}

/** `regularHours` de Business Profile. Sin tramos, el negocio no lo publica. */
export function weekFromProfile(regularHours: unknown): Week | null {
  const periods = (regularHours as Json | null)?.periods;
  if (!Array.isArray(periods)) return null;
  const week = emptyWeek();
  for (const period of periods as Json[]) {
    const day = profileDays.indexOf(String(period?.openDay ?? ""));
    const opens = profileClock(period?.openTime);
    const closes = profileClock(period?.closeTime);
    if (day < 0 || !opens || !closes) return null;
    week[isoDay(day)].push([opens, closes]);
  }
  return week;
}

function profileClock(raw: unknown): string | null {
  const time = (raw ?? {}) as Json;
  return clock(Number(time.hours ?? 0), Number(time.minutes ?? 0));
}

function profileTime(time: string) {
  const [hours, minutes] = time.split(":").map(Number);
  return { hours, minutes };
}

export function profileHours(week: Week) {
  return {
    periods: isoDays.flatMap((day) =>
      sorted(week[day] ?? []).map(([opens, closes]) => ({
        openDay: profileDays[Number(day) % 7],
        openTime: profileTime(opens),
        closeDay: profileDays[Number(day) % 7],
        closeTime: profileTime(closes),
      }))
    ),
  };
}

/**
 * Los días especiales de la ficha: los cerrados del ERP y los feriados en que
 * abre, más los que alguien escribió en Google para otra fecha. `ours` son las
 * fechas que escribió el ERP: si ya no las tiene, se quitan. `fillOnly` agrega
 * las que faltan sin tocar las que hay. `next` es null si no hay qué cambiar.
 */
export function profileSpecialHours(
  current: unknown,
  week: Week,
  days: ShopDay[],
  today: string,
  { ours = [], fillOnly = false }: { ours?: string[]; fillOnly?: boolean } = {},
): { next: { specialHourPeriods: Json[] } | null; ours: string[] } {
  const listed = (current as Json | null)?.specialHourPeriods;
  const upcoming = (Array.isArray(listed) ? listed as Json[] : [])
    .filter((period) =>
      (profileDate(period.endDate) ?? profileDate(period.startDate) ?? "") >= today
    );
  const known = new Set(upcoming.map((period) => profileDate(period.startDate)));
  const wanted = days
    .filter(({ day }) => !(fillOnly && known.has(day)))
    .map(({ day, closed }) => ({ day, periods: shopDayPeriods(day, closed, week) }))
    .filter(({ periods }) => periods.length > 0);
  const replaced = new Set(wanted.map(({ day }) => day));
  const dropped = new Set(ours.filter((date) => !days.some(({ day }) => day === date)));
  const kept = upcoming.filter((period) => {
    const date = profileDate(period.startDate) ?? "";
    return !replaced.has(date) && !dropped.has(date);
  });
  const next = [...kept, ...wanted.flatMap(({ periods }) => periods)];
  const written = new Set([
    ...ours.filter((date) => !dropped.has(date) && date >= today),
    ...replaced,
  ]);
  return {
    next: specialPrint(next) === specialPrint(upcoming) ? null : { specialHourPeriods: next },
    ours: [...written].sort(),
  };
}

function shopDayPeriods(day: string, closed: boolean, week: Week): Json[] {
  const [year, month, date] = day.split("-").map(Number);
  const startDate = { year, month, day: date };
  if (closed) return [{ startDate, closed: true }];
  const weekday = new Date(Date.UTC(year, month - 1, date)).getUTCDay();
  return sorted(week[isoDay(weekday)] ?? []).map(([opens, closes]) => ({
    startDate,
    openTime: profileTime(opens),
    endDate: startDate,
    closeTime: profileTime(closes),
  }));
}

function profileDate(raw: unknown): string | null {
  const date = raw as Json | null | undefined;
  if (!date?.year || !date?.month || !date?.day) return null;
  return `${date.year}-${String(date.month).padStart(2, "0")}-${String(date.day).padStart(2, "0")}`;
}

function specialPrint(periods: Json[]): string {
  return periods
    .map((period) =>
      period.closed === true
        ? `${profileDate(period.startDate)} cerrado`
        : `${profileDate(period.startDate)} ${profileClock(period.openTime)} ${
          profileClock(period.closeTime)
        }`
    )
    .sort()
    .join("|");
}

// ── Facebook ────────────────────────────────────────────────────────────────

/** El mapa `hours` de una página: mon_1_open, mon_1_close, mon_2_open… */
export function weekFromFacebook(hours: unknown): Week | null {
  const map = (hours ?? {}) as Json;
  if (Object.keys(map).length === 0) return null;
  const week = emptyWeek();
  facebookDays.forEach((name, index) => {
    for (const turn of [1, 2]) {
      const opens = map[`${name}_${turn}_open`];
      const closes = map[`${name}_${turn}_close`];
      if (typeof opens === "string" && typeof closes === "string") {
        week[String(index + 1)].push([opens.padStart(5, "0"), closes.padStart(5, "0")]);
      }
    }
  });
  return week;
}

export function facebookHours(week: Week): Record<string, string> {
  const map: Record<string, string> = {};
  facebookDays.forEach((name, index) => {
    // Facebook acepta dos tramos por día.
    sorted(week[String(index + 1)] ?? []).slice(0, 2).forEach(([opens, closes], turn) => {
      map[`${name}_${turn + 1}_open`] = opens;
      map[`${name}_${turn + 1}_close`] = closes;
    });
  });
  return map;
}

// ── Un texto (la biografía de Instagram) ────────────────────────────────────

const dayWord =
  "(?:lunes|martes|miercoles|jueves|viernes|sabados?|domingos?|mier|lun|mar|mie|jue|vie|sab|dom)(?![a-z])\\.?";
const daysPattern =
  `(?<!\\bdel\\s)\\b(?:${dayWord}(?:\\s*(?:,|/|-|–|—|\\by\\b|\\ba\\b|\\bal\\b|\\bhasta\\b)\\s*${dayWord})*` +
  `|[lmjvsd]\\s*(?:-|–|—|\\ba\\b)\\s*[lmjvsd]\\b)`;
const timePattern = "\\d{1,2}(?:[:.]\\d{2})?(?:\\s*(?:am|pm)\\b)?";
const timeTail = "(?:\\s*(?:hrs|hs|h)\\b\\.?)?";
const rangePattern =
  `${timePattern}${timeTail}\\s*(?:-|–|—|\\ba\\b|\\bhasta\\b)\\s*(?:las\\s+)?${timePattern}`;
const segmentPattern = `(${daysPattern})([^\\d\\n]{0,30}?)` +
  `(\\bcerrad[oa]s?\\b|${rangePattern}(?:${timeTail}\\s*(?:,|/|\\by\\b)\\s*(?:de\\s+)?${rangePattern})*)`;

type Segment = {
  days: string[];
  daysStart: number;
  hoursStart: number;
  end: number;
  spans: Span[];
};

/** Las letras sin tilde y en minúscula, una por una: la posición no se mueve. */
function plain(text: string): string {
  return Array.from({ length: text.length }, (_, index) => {
    const base = text[index].normalize("NFD")[0].toLowerCase();
    return base.length === 1 ? base : text[index];
  }).join("");
}

function dayNumber(word: string): number {
  const starts = ["lu", "ma", "mi", "ju", "vi", "sa", "do"];
  const byWord = starts.findIndex((start) => word.startsWith(start));
  // «L a V»: la M sola es martes, la primera de la semana.
  return byWord >= 0 ? byWord + 1 : "lm_jvsd".indexOf(word[0]) + 1;
}

function daysOf(expression: string): string[] {
  const days: number[] = [];
  let joiner = "";
  for (const [token] of expression.matchAll(/[a-z]+|[-–—,/]/g)) {
    if (/^(?:a|al|hasta|y|-|–|—|,|\/)$/.test(token)) {
      joiner = /^(?:y|,|\/)$/.test(token) ? "y" : "a";
      continue;
    }
    const day = dayNumber(token);
    if (joiner === "a" && days.length > 0) {
      for (let next = days[days.length - 1] % 7 + 1; next !== day; next = next % 7 + 1) {
        days.push(next);
      }
    }
    days.push(day);
    joiner = "";
  }
  return [...new Set(days)].map(String);
}

function textClock(raw: string): string | null {
  const [, hour, minute, half] = raw.match(/(\d{1,2})(?:[:.](\d{2}))?\s*(am|pm)?/) ?? [];
  let hours = Number(hour);
  if (half === "pm" && hours < 12) hours += 12;
  if (half === "am" && hours === 12) hours = 0;
  return clock(hours, Number(minute ?? 0));
}

function spansOf(expression: string): Span[] | null {
  if (expression.startsWith("cerrad")) return [];
  const times = [...expression.matchAll(new RegExp(timePattern, "g"))].map(([raw]) =>
    textClock(raw)
  );
  const spans: Span[] = [];
  for (let index = 0; index + 1 < times.length; index += 2) {
    const opens = times[index];
    let closes = times[index + 1];
    if (!opens || !closes) return null;
    // «10 a 7»: las siete de la tarde.
    if (closes <= opens) closes = clock(Number(closes.slice(0, 2)) + 12, Number(closes.slice(3)));
    if (!closes || closes <= opens) return null;
    spans.push([opens, closes]);
  }
  return spans.length > 0 ? spans : null;
}

function segmentsOf(text: string): Segment[] {
  const segments: Segment[] = [];
  for (const match of plain(text).matchAll(new RegExp(segmentPattern, "g"))) {
    const spans = spansOf(match[3]);
    if (!spans) continue;
    const daysStart = match.index;
    const hoursStart = daysStart + match[1].length + match[2].length;
    segments.push({
      days: daysOf(match[1]),
      daysStart,
      hoursStart,
      end: hoursStart + match[3].length,
      spans,
    });
  }
  return segments;
}

/** Lo que lee una persona en una página, línea por línea. */
export function visibleLines(html: string): string[] {
  return html
    .replace(/<(script|style|noscript|template)\b[\s\S]*?<\/\1>/gi, "\n")
    .replace(
      /<\/?(?:p|div|li|ul|ol|br|h[1-6]|section|article|header|footer|tr|table|a|button|dt|dd|dl|main|nav)\b[^>]*>/gi,
      "\n",
    )
    .replace(/<[^>]+>/g, " ")
    .replace(/&nbsp;|&#160;/g, " ")
    .replace(/&amp;/g, "&")
    .split("\n")
    .map((line) => line.replace(/\s+/g, " ").trim())
    .filter((line) => line !== "");
}

/** Los días que dice un texto, con sus horas. Vacío si no dice ninguno. */
export function weekFromText(text: string): Week {
  const week: Week = {};
  for (const { days, spans } of segmentsOf(text)) {
    for (const day of days) week[day] = sorted([...(week[day] ?? []), ...spans]);
  }
  return week;
}

/** El mismo texto con las horas del ERP. Null si ya las dice. */
export function textWithHours(text: string, week: Week): string | null {
  let next = text;
  // De atrás hacia adelante: lo reemplazado no mueve lo que falta.
  for (const segment of segmentsOf(text).reverse()) {
    const wanted = segment.days.map((day) => sorted(week[day] ?? []));
    if (wanted.every((spans) => JSON.stringify(spans) === JSON.stringify(segment.spans))) continue;
    const alike = wanted.every((spans) => JSON.stringify(spans) === JSON.stringify(wanted[0]));
    const written = text.slice(segment.hoursStart, segment.end);
    next = alike
      ? next.slice(0, segment.hoursStart) + writtenSpans(written, wanted[0]) +
        next.slice(segment.end)
      : next.slice(0, segment.daysStart) + writtenDays(segment.days, week) +
        next.slice(segment.end);
  }
  return next === text ? null : next;
}

function writtenSpans(written: string, spans: Span[]): string {
  if (spans.length === 0) return "cerrado";
  const times = spans.flat();
  const places = [...plain(written).matchAll(new RegExp(timePattern, "g"))];
  if (places.length !== times.length) {
    return spans.map(([opens, closes]) => `${opens} a ${closes}`).join(" y ");
  }
  let next = written;
  for (let index = places.length - 1; index >= 0; index -= 1) {
    const start = places[index].index;
    next = next.slice(0, start) + timeLike(places[index][0], times[index]) +
      next.slice(start + places[index][0].length);
  }
  return next;
}

/** La hora nueva escrita como estaba la anterior: «19», «19:00», «19.00» o «7 pm». */
function timeLike(written: string, time: string): string {
  const [hours, minutes] = time.split(":");
  const half = /(\s*)(?:am|pm)$/.exec(written);
  const hour = half ? String(Number(hours) % 12 || 12) : String(Number(hours));
  const separator = written.includes(".") ? "." : ":";
  const bare = !/[:.]/.test(written) && minutes === "00";
  const padded = /^0\d/.test(written) ? hour.padStart(2, "0") : hour;
  return `${padded}${bare ? "" : separator + minutes}${
    half ? half[1] + (Number(hours) >= 12 ? "pm" : "am") : ""
  }`;
}

/** «Lunes a viernes de 10:30 a 19:00, Sábado de 10:30 a 15:30». */
export function hoursInWords(week: Week): string {
  return writtenDays(isoDays.filter((day) => (week[day] ?? []).length > 0), week);
}

function writtenDays(days: string[], week: Week): string {
  const groups: { days: number[]; spans: Span[] }[] = [];
  for (const day of days.map(Number).sort()) {
    const spans = sorted(week[String(day)] ?? []);
    const last = groups[groups.length - 1];
    if (
      last && last.days[last.days.length - 1] === day - 1 &&
      JSON.stringify(last.spans) === JSON.stringify(spans)
    ) last.days.push(day);
    else groups.push({ days: [day], spans });
  }
  return groups.map(({ days, spans }) => {
    const first = dayWords[days[0] - 1];
    const last = dayWords[days[days.length - 1] - 1].toLowerCase();
    const name = days.length === 1 ? first : `${first} ${days.length === 2 ? "y" : "a"} ${last}`;
    const hours = spans.map(([opens, closes]) => `${opens} a ${closes}`).join(" y ");
    return hours ? `${name} de ${hours}` : `${name} cerrado`;
  }).join(", ");
}
