  /* =================== La visita =================== */
  const IMG = {
    "v-buscar": [800, 1440, "Venta Rápida: la búsqueda camara 29 con tres cámaras, su precio y cuántas quedan"],
    "v-carro": [800, 1440, "Venta Rápida con una cámara en el carro y el botón Cobrar $6.000"],
    "v-tarjeta": [800, 1440, "Cobrar con Tarjeta de débito: Incluye IVA quedó puesto"],
    "v-efectivo": [800, 1440, "Cobrar en efectivo: recibió $10.000 y el vuelto es $4.000"],
    "k-contar": [2000, 1667, "Contar la caja: cuántos billetes y monedas de cada uno"],
    "k-falta": [2000, 1667, "Faltan $29.900: un flete sin anotar, un cobro por corregir y otras salidas"],
  };
  const BARRA = "En la barra derecha", PC = "En el computador";
  const STEPS = [["Preguntan por algo", "Venta Rápida"], ["Cobrar", "El medio y el vuelto"], ["No está en el estante", "Lo contado manda"], ["Sale plata de la caja", "Un flete, algo chico"], ["Contar la caja", "Billetes, y qué falta"], ["Otros casos", "Y si algo no sale"]];
  const BEATS = [
    { s: 1, scene: "pregunta", title: "Clemente quiere una cámara", text: "No deja ninguna bici: es una venta, no un trabajo.", note: "Clemente y sus montos son un ejemplo. Las pantallas son las de verdad." },
    { s: 1, img: "v-buscar", k: BARRA, hs: [2.4, 5.6, 95, 7], tag: "Con sus palabras", title: "1. «Venta Rápida», y se busca", text: "Se abre encima de lo que se estaba haciendo. Sin tilde o con el código también aparece." },
    { s: 1, img: "v-buscar", k: BARRA, hs: [74, 14.2, 23.8, 27.8], tag: "Precio y cuántas", title: "2. Se mira cuántas quedan", text: "En rojo, no hay. La «i» abre su ficha. Se toca la que lleva." },
    { s: 1, img: "v-carro", k: BARRA, hs: [2.4, 13, 95, 10.4], tag: "Lo que lleva", title: "Queda en el carro", text: "Con + y − se cambia cuántas. Se siguen sumando cosas de la misma forma." },

    { s: 2, scene: "medios", title: "¿Con qué paga?", text: "Se pregunta antes de tocar «Cobrar»." },
    { s: 2, img: "v-tarjeta", k: BARRA, hs: [2, 32.8, 96, 25.4], tag: "Tarjeta", title: "3. Con tarjeta", text: "Primero se pasa por la máquina. Aprobada, «Confirmar Pago».", tags: [["auto", "Solo", "Con tarjeta queda puesto «Incluye IVA (19%)»."]] },
    { s: 2, img: "v-efectivo", k: BARRA, hs: [3, 51.4, 94, 27.6], tag: "El vuelto", title: "4. En efectivo", text: "Se escribe con cuánto pagó y dice el vuelto. Después, «Confirmar Pago».", tags: [["auto", "Solo", "Queda la venta, el pago y una unidad menos en el stock."]] },
    { s: 2, scene: "dosMedios", title: "¿Con dos medios?", text: "Venta Rápida toma uno solo. Para dos, Ventas y «Nueva factura»: se cobra la primera parte y después el resto." },

    { s: 3, scene: "noEsta", title: "Dice que hay, y no está", text: "Primero se busca bien. Si no aparece, Inventario y «Contar»: el grupo de esa pieza, con lo que hay de cada una.", tags: [["auto", "Solo", "El stock queda en lo contado y se anota quién contó."]] },

    { s: 4, scene: "flete", title: "5. Sale plata de la caja", text: "Un flete por pagar, algo de aseo. Se anota al tiro en «Gastos Rápidos», en la barra derecha, con «Efectivo».", tags: [["person", "Una persona", "Guarda la boleta o el comprobante."], ["na", "Sin anotarlo", "Aparece como plata que falta al contar."]] },

    { s: 5, scene: "cierra", title: "6. Contar la caja", text: "Una vez por semana sale en «Hoy», cerca del cierre. También está en Contabilidad, «Caja», para contarla cuando se quiera." },
    { s: 5, img: "k-contar", k: PC, hs: [2, 6.8, 44, 46], tag: "Cuántos hay", title: "7. Billetes y monedas", text: "Se pone cuántos hay de cada uno. Cuánto debería haber no se muestra todavía: se cuenta lo que hay." },
    { s: 5, img: "k-falta", k: PC, hs: [47.4, 25, 45.6, 20], tag: "Lo más probable", title: "8. Si no calza, dice por qué puede ser", text: "Un flete que nadie anotó, un cobro que llegó por transferencia. Con un toque queda corregido." },
    { s: 5, img: "k-falta", k: PC, hs: [47.4, 44.2, 45.6, 17.4], tag: "Otra cosa", title: "O se dice qué fue", text: "Una compra chica, un adelanto, plata que se llevó al banco." },
    { s: 5, img: "k-falta", k: PC, hs: [48, 74, 24, 5], tag: "Aunque no calce", title: "9. «Guardar», aunque no calce", text: "Lo que no se explica queda como diferencia, y la caja parte desde lo contado." },

    { s: 6, sheet: "noSale", k: "Si algo no sale", title: "Los casos de todos los días", text: "Ninguno detiene la venta." },
    { s: 6, sheet: "resumen", k: "De un vistazo", title: "Los nueve pasos", text: "Lo amarillo lo hace una persona. Lo azul pasa solo." },
  ];

  /* =================== Láminas =================== */
  const ICON = {
    tick: '<svg viewBox="0 0 20 20" width="18" height="18" aria-hidden="true"><path d="M5 10.4l3.2 3.2L15 6.8" fill="none" stroke="currentColor" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round"/></svg>',
  };
  const I = (i) => ` style="--i:${i}"`;
  const SHEETS = {
    noSale: () => {
      const c = [
        ["No aparece en la búsqueda", "Con menos palabras, o la marca. El «Asistente IA» también busca."],
        ["Otro precio, sólo por hoy", "Se toca el precio en el carro. La ficha no cambia."],
        ["La máquina rechazó la tarjeta", "«Confirmar Pago» no se toca. Se cambia el medio."],
        ["Le cobré con el medio equivocado", "En Ventas se abre esa factura, «Deshacer pago», y se cobra de nuevo con el que corresponde."],
        ["Quiere devolverlo", "En Ventas, «Facturas de venta»: esa venta y «Correcciones»."],
        ["Pide algo que no hay", "Se anota en su chat o en una cotización. No se cobra lo que no está."],
        ["Se cortó internet al cobrar", "La venta queda en el equipo y sale sola. No se cobra de nuevo."],
        ["Conté mal la caja", "«Contar de nuevo»: antes de dos horas reemplaza al anterior."],
      ];
      return `<div class="sheet-in"><div class="box"${I(0)}><ul class="cases anchos">${c.map((x) => `<li><b>${x[0]}</b><span>${x[1]}</span></li>`).join("")}</ul></div></div>`;
    },
    resumen: () => {
      const r = [
        ["1", "«Venta Rápida»", "Se busca lo que pidió."], ["2", "Cuántas quedan", "Se toca la que lleva."],
        ["3", "Con tarjeta", "Primero la máquina."], ["4", "En efectivo", "Con cuánto pagó."], ["", "Venta, pago y stock", ""],
        ["5", "«Gastos Rápidos»", "Cada vez que sale plata de la caja."],
        ["6", "«Contar la caja»", "Una vez por semana."], ["7", "Billetes y monedas", "Lo que hay."], ["", "Propone qué falta", ""], ["8", "Se corrige con un toque", ""], ["9", "«Guardar»", "Aunque no calce."],
      ];
      return `<div class="sheet-in"><div class="box"${I(0)}><ol class="chain dos">${r.map((x, i) => `<li${I(i * 0.5 + 1)}><span class="ic ${/^\d+$/.test(x[0]) ? "p" : ""}">${parseInt(x[0], 10) || ICON.tick}</span><span><b>${x[1]}</b>${x[2] ? `<small>${x[2]}</small>` : ""}</span></li>`).join("")}</ol>
        <div class="legend"><span><i class="sw" style="background:var(--mark)"></i> Una persona</span><span><i class="sw" style="background:var(--auto)"></i> Solo</span></div></div></div>`;
    },
  };
