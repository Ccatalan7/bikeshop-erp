  /* =================== Piezas de esta visita =================== */
  const cliente = (arms, c) => person({ x: 262, c: c || "client", arms: arms || [[244, 229, 238, 262], [280, 229, 312, 234, 340, 228]] });
  const vitrina = (x) => shelf(x, 118) + [0, 1, 2].map((r) => [0, 1, 2, 3].map((i) => `<rect class="${["s-box", "s-sup", "s-sys", "s-tape"][(r + i) % 4]}" x="${x + 16 + i * 42}" y="${144 + r * 58}" width="30" height="32" rx="4"/>`).join("")).join("");
  const billete = (x, y, t) => `<rect class="s-ok" x="${x}" y="${y}" width="54" height="28" rx="4"/><circle fill="#fff" opacity=".85" cx="${x + 27}" cy="${y + 14}" r="9"/>` + T(x + 27, y + 42, [t], { size: 12, cls: "tl", anchor: "middle" });
  const cajon = (x, y) => `<rect class="s-dev" x="${x}" y="${y}" width="210" height="62" rx="8"/><rect class="s-scr" x="${x + 9}" y="${y + 9}" width="192" height="44" rx="5"/>` + [0, 1, 2].map((i) => `<rect class="s-ok" x="${x + 18 + i * 60}" y="${y + 18}" width="50" height="26" rx="4"/>`).join("");

  /* =================== Escenas =================== */
  const SCENES = {
    portada: () => svg(
      vitrina(20) +
      meson((x, y, w, h) => T(x + 10, y + 21, ["Venta Rápida"], { size: 14, weight: 700 }) + bar(x + 10, y + 44, 84) + T(x + w - 12, y + 52, ["$6.000"], { size: 15, weight: 700, anchor: "end" }) + btn(x + 12, y + h - 30, w - 24, 23, "Cobrar", true, 12.5)) +
      cliente() + bubble(222, 22, ["¿Tienen cámaras 29?"], { size: 18, tail: [262, 288, 264, 172] }) +
      floorLabel(262, "Clemente") + floorLabel(575, "Mesón"),
      "Un cliente pregunta en el mesón por una cámara aro 29; en el computador está abierta Venta Rápida."),

    pregunta: () => svg(
      vitrina(20) + meson((x, y, w) => T(x + 10, y + 21, ["Venta Rápida"], { size: 14, weight: 700 }) + `<rect class="s-field" x="${x + 10}" y="${y + 32}" width="${w - 20}" height="20" rx="5"/>` + T(x + 18, y + 46, ["camara 29"], { size: 11.5, weight: 700 }) + bar(x + 10, y + 64, 112) + bar(x + 10, y + 78, 92)) +
      cliente() + bubble(206, 22, ["¿Tienen cámaras 29?"], { size: 19, tail: [256, 284, 264, 172] }) +
      floorLabel(262, "Clemente") + floorLabel(575, "Mesón"),
      "Clemente pide una cámara aro 29 y en el mesón se busca en Venta Rápida."),

    medios: () => svg(
      meson((x, y, w, h) => T(x + 10, y + 21, ["Cobrar"], { size: 14, weight: 700 }) + T(x + w - 12, y + 21, ["$6.000"], { size: 14, weight: 700, anchor: "end" }) + btn(x + 10, y + 32, 72, 22, "Efectivo", false, 11.5) + btn(x + 88, y + 32, 72, 22, "Débito", false, 11.5) + btn(x + 10, y + 62, 72, 22, "Crédito", false, 11.5) + btn(x + 88, y + 62, 72, 22, "Transf.", false, 11.5)) +
      cliente([[244, 229, 238, 262], [280, 229, 306, 222, 330, 214]]) + card(322, 196, 0.8) +
      A("a-pop", 0.6, bubble(150, 22, ["Con débito."], { size: 20, tail: [240, 266, 264, 172] })) +
      floorLabel(262, "Clemente") + floorLabel(575, "Mesón"),
      "Clemente paga con su tarjeta de débito; en el computador están los cuatro medios de pago."),

    dosMedios: () => svg(
      meson((x, y, w) => T(x + 10, y + 21, ["Nueva factura"], { size: 14, weight: 700 }) + [["Efectivo", "$10.000"], ["Débito", "$12.000"]].map((r, i) => T(x + 10, y + 46 + i * 20, [r[0]], { size: 12 }) + T(x + w - 12, y + 46 + i * 20, [r[1]], { size: 12.5, weight: 700, anchor: "end" })).join("")) +
      cliente([[244, 229, 226, 216, 210, 206], [280, 229, 306, 222, 330, 214]]) + card(322, 196, 0.8) + billete(164, 184, "") +
      bubble(86, 20, ["La mitad en efectivo", "y el resto con tarjeta."], { size: 18, tail: [236, 266, 262, 172] }) +
      floorLabel(262, "Clemente") + floorLabel(575, "Mesón"),
      "Clemente quiere pagar una parte en efectivo y el resto con tarjeta."),

    noEsta: () => svg(
      shelf(60, 100) + [0, 1, 3].map((i) => `<rect class="s-box" x="${76 + i * 42}" y="126" width="30" height="32" rx="4"/>`).join("") + `<rect class="ring a-pulse" x="156" y="122" width="38" height="40" rx="8"/>` + T(175, 150, ["?"], { size: 24, weight: 700, anchor: "middle" }) +
      person({ x: 318, c: "staff", apron: true, arms: [[300, 229, 276, 196, 262, 166], [336, 229, 344, 262]] }) +
      A("a-rise", 0.4, doc(396, 24, 226, "Contar", [["El ERP dice", "4"], ["En el estante", "3"]])) + A("a-pop", 1.2, chip(420, 150, "Queda en 3", "#2E9E5B")) +
      floorLabel(155, "El estante") + floorLabel(318, "Quien atiende"),
      "En el estante falta una pieza que el ERP dice que hay; se cuenta y el ERP queda con lo contado."),

    cierra: () => svg(
      meson((x, y, w, h) => T(x + 10, y + 21, ["Hoy"], { size: 15, weight: 700 }) + bar(x + 10, y + 34, 90) + bar(x + 10, y + 47, 116) + btn(x + 12, y + h - 34, w - 24, 25, "Contar la caja", true, 12.5)) +
      cajon(60, 236) + billete(74, 158, "$20.000") + billete(140, 158, "$10.000") + billete(206, 158, "$5.000") +
      clock(48, 56, "Lun 28, 18:20") + floorLabel(165, "La caja") + floorLabel(575, "Mesón"),
      "Cerca del cierre, la caja está abierta sobre el mesón con sus billetes, y «Hoy» ofrece Contar la caja."),

    flete: () => svg(
      truck(24, "FLETE") + box(214, F, 46) + box(222, F - 46, 32) +
      person({ x: 306, c: "staff", apron: true, arms: [[288, 229, 270, 236, 262, 244], [324, 229, 346, 220, 358, 206]] }) + billete(346, 176, "") +
      A("a-rise", 0.5, doc(420, 22, 204, "Gastos Rápidos", [["Qué fue", "Flete"], ["Con qué", "Efectivo"]], { total: ["Total", "$11.900"] })) +
      A("a-pop", 1.4, chip(424, 180, "Sale de la caja", "#F5B800")) +
      floorLabel(118, "Llega un pedido") + floorLabel(306, "Quien recibe"),
      "Llega un pedido con el flete por pagar: se paga con plata de la caja y se anota al tiro en Gastos Rápidos."),
  };
