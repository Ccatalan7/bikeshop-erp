import { assertEquals } from "https://deno.land/std@0.168.0/testing/asserts.ts";
import {
  facebookHours,
  profileHours,
  profileSpecialHours,
  sameHours,
  textWithHours,
  visibleLines,
  type Week,
  weekFromFacebook,
  weekFromPlaces,
  weekFromProfile,
  weekFromText,
} from "./business_hours.ts";

const shop: Week = {
  "1": [["10:30", "19:00"]],
  "2": [["10:30", "19:00"]],
  "3": [["10:30", "19:00"]],
  "4": [["10:30", "19:00"]],
  "5": [["10:30", "19:00"]],
  "6": [["10:30", "15:30"]],
  "7": [],
};
const lunch: Week = { ...shop, "1": [["10:00", "14:00"], ["15:00", "19:00"]] };

Deno.test("las dos formas de Google dicen la misma semana", () => {
  const places = weekFromPlaces({
    periods: [1, 2, 3, 4, 5].map((day) => ({
      open: { day, time: "1030" },
      close: { day, time: "1900" },
    })).concat([{ open: { day: 6, time: "1030" }, close: { day: 6, time: "1530" } }]),
  });
  assertEquals(places, shop);
  assertEquals(weekFromProfile(profileHours(shop)), shop);
  assertEquals(weekFromProfile(profileHours(lunch)), lunch);
});

Deno.test("Google omite lo que vale cero y un horario a medias no se lee", () => {
  assertEquals(
    weekFromProfile({
      periods: [{
        openDay: "SUNDAY",
        openTime: { hours: 9 },
        closeDay: "SUNDAY",
        closeTime: { hours: 13 },
      }],
    })?.["7"],
    [["09:00", "13:00"]],
  );
  assertEquals(weekFromProfile({ periods: [{ openDay: "LUNES" }] }), null);
  assertEquals(weekFromPlaces({ periods: [{ open: { day: 1, time: "0000" } }] }), null);
  assertEquals(weekFromPlaces(undefined), null);
  assertEquals(weekFromProfile(undefined), null);
});

Deno.test("Facebook ida y vuelta, con pausa", () => {
  assertEquals(weekFromFacebook(facebookHours(lunch)), lunch);
  assertEquals(facebookHours(shop).sat_1_close, "15:30");
  assertEquals(facebookHours(shop).sun_1_open, undefined);
  assertEquals(weekFromFacebook({}), null);
  assertEquals(weekFromFacebook(undefined), null);
  assertEquals(weekFromFacebook({ mon_1_open: "9:00", mon_1_close: "13:00" })?.["1"], [[
    "09:00",
    "13:00",
  ]]);
});

Deno.test("los días especiales: cierra, abre en feriado y respeta lo que otro escribió", () => {
  const theirs = {
    startDate: { year: 2026, month: 12, day: 31 },
    openTime: { hours: 10, minutes: 30 },
    closeTime: { hours: 14 },
  };
  const past = { startDate: { year: 2026, month: 9, day: 18 }, closed: true };
  const days = [{ day: "2027-01-01", closed: true }, { day: "2027-06-29", closed: false }];
  const { next, ours } = profileSpecialHours(
    { specialHourPeriods: [past, theirs] },
    shop,
    days,
    "2026-12-25",
  );
  assertEquals(next?.specialHourPeriods, [
    theirs,
    { startDate: { year: 2027, month: 1, day: 1 }, closed: true },
    {
      startDate: { year: 2027, month: 6, day: 29 },
      openTime: { hours: 10, minutes: 30 },
      endDate: { year: 2027, month: 6, day: 29 },
      closeTime: { hours: 19, minutes: 0 },
    },
  ]);
  assertEquals(ours, ["2027-01-01", "2027-06-29"]);
  assertEquals(profileSpecialHours(next, shop, days, "2026-12-25", { ours }).next, null);
  assertEquals(profileSpecialHours(undefined, shop, [], "2026-12-25").next, null);
});

Deno.test("un cierre que se quita del ERP se quita de Google, y sólo ése", () => {
  const closedOn = (month: number, day: number) => ({
    startDate: { year: 2027, month, day },
    closed: true,
  });
  const { next, ours } = profileSpecialHours(
    { specialHourPeriods: [closedOn(1, 15), closedOn(2, 20)] },
    shop,
    [],
    "2026-12-25",
    { ours: ["2027-01-15"] },
  );
  assertEquals(next?.specialHourPeriods, [closedOn(2, 20)]);
  assertEquals(ours, []);
});

Deno.test("en una revisión se agregan los días que faltan sin tocar los que hay", () => {
  const open = {
    startDate: { year: 2027, month: 1, day: 1 },
    openTime: { hours: 12 },
    closeTime: { hours: 15 },
  };
  const days = [{ day: "2027-01-01", closed: true }, { day: "2027-03-26", closed: true }];
  const filled = profileSpecialHours({ specialHourPeriods: [open] }, shop, days, "2026-12-25", {
    fillOnly: true,
  });
  assertEquals(filled.next?.specialHourPeriods, [
    open,
    { startDate: { year: 2027, month: 3, day: 26 }, closed: true },
  ]);
  assertEquals(filled.ours, ["2027-03-26"]);
});

const biography =
  "Mecánica de Bicicletas / Tienda ⚙️🛠️\nHorarios:\nAbiertos de Lunes a Viernes de 10:00 a 18:30\n" +
  "Atención Sábados de 10:30 a 15:00";

Deno.test("la biografía dice otro horario y se corrige sin tocar el resto", () => {
  const said = weekFromText(biography);
  assertEquals(said["3"], [["10:00", "18:30"]]);
  assertEquals(said["6"], [["10:30", "15:00"]]);
  assertEquals(said["7"], undefined);
  assertEquals(sameHours(said, shop), false);
  const next = textWithHours(biography, shop);
  assertEquals(
    next,
    "Mecánica de Bicicletas / Tienda ⚙️🛠️\nHorarios:\nAbiertos de Lunes a Viernes de 10:30 a 19:00\n" +
      "Atención Sábados de 10:30 a 15:30",
  );
  assertEquals(sameHours(weekFromText(next!), shop), true);
  assertEquals(textWithHours(next!, shop), null);
});

Deno.test("otras maneras de escribirlo", () => {
  assertEquals(weekFromText("L-V 10:30-19:00 hrs | Sáb 10:30-15:30 hrs"), without(shop, "7"));
  assertEquals(weekFromText("Lun a Vie: 10.30 a 19.00 / Sáb.: 10.30 a 15.30"), without(shop, "7"));
  assertEquals(weekFromText("lunes, miércoles y viernes 10 a 7"), {
    "1": [["10:00", "19:00"]],
    "3": [["10:00", "19:00"]],
    "5": [["10:00", "19:00"]],
  });
  assertEquals(weekFromText("Lunes a viernes de 10 a 14 y de 15 a 19 hrs. Domingos cerrado")["2"], [
    ["10:00", "14:00"],
    ["15:00", "19:00"],
  ]);
  assertEquals(weekFromText("Domingos cerrado"), { "7": [] });
  assertEquals(weekFromText("Lunes a viernes 10:30 am - 7 pm")["5"], [["10:30", "19:00"]]);
});

Deno.test("un texto sin horario no dice ninguno", () => {
  assertEquals(weekFromText("Taller en Viña del Mar, Álvarez 32, local 17. +56 9 1234 5678"), {});
  assertEquals(weekFromText("Lunes de ofertas"), {});
  assertEquals(weekFromText(""), {});
  assertEquals(textWithHours("Lunes de ofertas", shop), null);
});

Deno.test("lo que dice una página, como la lee una persona", () => {
  const html = "<head><style>.lunes{}</style><script>'Lunes 9:00 a 18:00'</script></head>" +
    "<ul><li><span>Lunes a Viernes</span><span>10:30 - 19:00</span></li><li><b>Sábado</b>10:30 - 15:30</li>" +
    "<li>Domingo<span>Cerrado</span></li></ul><p>Domingo 7, de 16:00 a 17:00</p>";
  const lines = visibleLines(html);
  assertEquals(lines, [
    "Lunes a Viernes 10:30 - 19:00",
    "Sábado 10:30 - 15:30",
    "Domingo Cerrado",
    "Domingo 7, de 16:00 a 17:00",
  ]);
  assertEquals(lines.map((line) => Object.keys(weekFromText(line)).length), [5, 1, 1, 0]);
  assertEquals(weekFromText("Sábado10:30 - 15:30"), { "6": [["10:30", "15:30"]] });
});

Deno.test("la hora nueva se escribe como estaba", () => {
  assertEquals(textWithHours("L a V 10 a 18 hrs", shop), "L a V 10:30 a 19 hrs");
  assertEquals(textWithHours("Lunes 9.00 a 18.30", shop), "Lunes 10.30 a 19.00");
  assertEquals(textWithHours("Sábado 10:30 am - 3 pm", shop), "Sábado 10:30 am - 3:30 pm");
  assertEquals(
    textWithHours("Lunes a domingo 10 a 19", shop),
    "Lunes a viernes de 10:30 a 19:00, Sábado de 10:30 a 15:30, Domingo cerrado",
  );
  assertEquals(textWithHours("Domingo 10 a 14", shop), "Domingo cerrado");
  assertEquals(textWithHours("Lunes 10:30 a 19:00", lunch), "Lunes 10:00 a 14:00 y 15:00 a 19:00");
});

function without(week: Week, day: string): Week {
  return Object.fromEntries(Object.entries(week).filter(([key]) => key !== day));
}
