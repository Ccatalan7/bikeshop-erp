  /* =================== La visita =================== */
  const IMG = {
    "h-pedir": [760, 1560, "Hoy: Pedir a Distribuidora Norte, $47.600, dos agotadas y tres cosas en total"],
    "p-ficha": [760, 1560, "Pedir a Distribuidora Norte: $47.600 con IVA, cabe en el mes, y las tres cosas con su cantidad y su precio"],
    "p-cantidad": [760, 1560, "La cámara 27.5 abierta: su medida, el precio, menos, 8, más y Sacar"],
    "p-escrito": [760, 1560, "El chat de Distribuidora Norte con el pedido escrito y sin enviar"],
    "q-contesto": [760, 1560, "La cotización 4123: falta una de tres, la cámara 29 no aparece y el cassette subió"],
    "c-camino": [824, 580, "Compras: la caja de Distribuidora Norte en el taller, sin ingresar, y otro pedido en camino con el día en que llega"],
    "h-llego": [760, 1560, "Hoy: Caja de Distribuidora Norte, para Benjamín, con el botón Ingresar"],
    "b-marca": [868, 1828, "La caja: tres productos, dos ya marcados, y abajo el número, la fecha y el total de la factura"],
    "b-falta": [868, 1828, "La cámara 29: pedidas 3, venían 2, y La cobraron"],
    "b-lista": [868, 1828, "La caja ingresada: 11 unidades, Benjamín esperaba, cuántas hay ahora y una cobrada que no venía"],
    "d-debe": [760, 1560, "El chat de Distribuidora Norte: Nos debe cámara 29, con el botón Recordárselo"],
  };
  const BARRA = "En la barra derecha", CAJA = "En el celular o en el computador";
  const STEPS = [["Qué falta", "«Hoy» dice a quién pedirle"], ["El pedido", "Cuánto es, y si cabe"], ["Se pide", "Por su chat"], ["Contesta", "Qué viene y qué no"], ["En camino", "Qué día llega"], ["Llega la caja", "Se cuenta y se marca"], ["Lo que no venía", "Queda debiéndolo"], ["Otros casos", "Y si algo no calza"]];
  const BEATS = [
    { s: 1, scene: "falta", title: "Dos ganchos vacíos, y otro casi", text: "El ERP lleva la cuenta con lo que se vende y lo que llega. Si dice otra cosa que el estante, manda el estante.", tags: [["na", "Ojo", "Lo que cree que hay no lo pide. Se corrige en Inventario, con «Contar»."]], note: "Distribuidora Norte, Alex y los montos son un ejemplo. Las pantallas son las de verdad." },
    { s: 1, img: "h-pedir", k: BARRA, hs: [3.4, 22.6, 80.6, 9.9], tag: "Toca pedirle", title: "1. «Hoy» dice a quién pedirle", text: "Cuánto suma, cuántas cosas ya no quedan y hace cuánto no se le compra.", tags: [["person", "Todo lo demás", "En Compras, «Lo que no puede faltar»: cada proveedor con lo suyo."]] },

    { s: 2, img: "p-ficha", k: BARRA, hs: [3.2, 7.2, 80.8, 13.8], tag: "Lo que queda del mes", title: "2. Cuánto es, y si cabe", text: "«Cabe» es contra lo que queda para comprar este mes. Si dice «Se pasa», se saca lo que puede esperar." },
    { s: 2, img: "p-cantidad", k: BARRA, hs: [3.2, 22.6, 80.8, 19.4], tag: "Se toca y se abre", title: "3. Cada cosa, con su cantidad", text: "Viene puesta la que conviene. Se cambia con − y +, o «Sacar».", tags: [["na", "Se mira", "La medida y la válvula: una 27.5 no le sirve a una 29."]] },

    { s: 3, img: "p-escrito", k: BARRA, hs: [2.4, 79.6, 82.4, 19.4], tag: "Todavía no sale", title: "4. «Escribirle el pedido»", text: "Queda escrito en su chat. Se lee entero y se envía con el botón azul.", tags: [["person", "Por otro lado", "Si se pidió en su página o por teléfono: «Ya lo pedí», en «⋯»."]] },
    { s: 3, scene: "pedido", k: "Donde el proveedor", title: "Así le llega a Alex", text: "Cuántas y de qué medida. Con eso arma la cotización.", tags: [["na", "Más de 24 horas", "Si hace más que no escribe, sale un saludo primero. El pedido espera arriba, con «Usar»."]] },

    { s: 4, img: "q-contesto", k: BARRA, hs: [0, 13.8, 87.4, 30.4], tag: "Contra lo que se pidió", title: "5. Lo que contestó", text: "A los pocos minutos sale arriba de su chat: qué no aparece, qué viene en menor cantidad y qué subió. «Preguntar» deja escrito el mensaje." },
    { s: 4, scene: "paga", k: "Por su chat", title: "Con el total claro, se transfiere", text: "A quien paga le sale en «Hoy», «Transferir a» y el proveedor, con el monto." },

    { s: 5, img: "c-camino", k: "En Compras", hs: [2.4, 50.6, 95, 44], tag: "Con su día", title: "6. Qué viene, y cuándo", text: "Compras, «Facturas de compra», arriba de la lista. Lo que ya viene no se pide de nuevo.", tags: [["auto", "Solo", "Aparece con el correo o la factura que manda el proveedor."]] },

    { s: 6, scene: "cuenta", title: "7. Se abre y se cuenta", text: "Con la factura al lado: cuántas venían de verdad, no cuántas dice el papel." },
    { s: 6, img: "h-llego", k: BARRA, hs: [3.4, 22.6, 80.6, 14.6], tag: "Y quién la espera", title: "8. «Ingresar»", text: "En «Hoy», o en Compras. También dice si alguien espera algo de esa caja.", tags: [["person", "Sigue «En camino»", "Y ya está aquí: en Compras, «Ver» abre la misma caja."]] },
    { s: 6, img: "b-marca", k: CAJA, hs: [5.5, 19.7, 89, 21.8], tag: "Lo que salió de la caja", title: "9. Se marca lo que venía", text: "La cantidad ya está puesta. Si venía otra, se escribe." },
    { s: 6, img: "b-marca", k: CAJA, hs: [5.5, 46.9, 89, 19.2], tag: "La factura", title: "10. El número y el total", text: "Como salen en el papel. Abajo dice si es lo mismo que se pagó." },
    { s: 6, img: "b-falta", k: CAJA, hs: [5.5, 26.8, 89, 13.8], tag: "Pedidas 3, venían 2", title: "11. Si venían menos, ¿las cobraron?", text: "Se mira en la factura. «La cobraron»: el proveedor queda debiéndola. «No la cobraron»: entra sólo lo que venía." },
    { s: 6, img: "b-lista", k: CAJA, hs: [5.5, 30.6, 89, 10.8], tag: "Ya puede seguir", title: "12. Ingresada", text: "Se guarda cada cosa. Lo que alguien esperaba va a su trabajo: «Abrir».", tags: [["auto", "Solo", "Entran la compra, su pago y el stock, todo junto."]] },

    { s: 7, img: "b-lista", k: CAJA, hs: [5.5, 70.5, 89, 11.3], tag: "Se le escribe al tiro", title: "13. Lo que cobraron y no venía", text: "«Escribirle a Distribuidora Norte» deja el reclamo escrito en su chat. Se lee y se envía." },
    { s: 7, img: "d-debe", k: BARRA, hs: [0, 13.8, 87.4, 9.4], tag: "Hasta que la mande", title: "14. «Nos debe», arriba de su chat", text: "«Recordárselo» deja escrito otro mensaje. Cuando la manda, se abre y «Llegó».", tags: [["auto", "Solo", "Sale también en el pedido siguiente y al ingresar su caja."]] },

    { s: 8, sheet: "noCalza", k: "Si algo no calza", title: "Los casos de todos los días", text: "Ninguno deja la caja sin ingresar." },
    { s: 8, sheet: "resumen", k: "De un vistazo", title: "Los catorce pasos", text: "Lo amarillo lo hace una persona. Lo azul pasa solo." },
  ];

  /* =================== Láminas =================== */
  const ICON = {
    tick: '<svg viewBox="0 0 20 20" width="18" height="18" aria-hidden="true"><path d="M5 10.4l3.2 3.2L15 6.8" fill="none" stroke="currentColor" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round"/></svg>',
  };
  const I = (i) => ` style="--i:${i}"`;
  const SHEETS = {
    noCalza: () => {
      const c = [
        ["No aparece, o dice «Ingresar con la factura»", "En Compras, «Nuevo documento». El ícono «Escanear comprobante (OCR)» lee la foto."],
        ["No alcancé a terminarla", "Lo marcado queda en ese equipo. Se abre de nuevo y se sigue."],
        ["Se ingresó mal", "No se ingresa otra vez. El «Asistente IA» dice cómo volver atrás esa compra."],
        ["Hay que comprar algo cerca, hoy", "«Gastos Rápidos», con su boleta. La cuenta se elige sola con lo que se escribe."],
        ["Cobran el flete al entregar", "También en «Gastos Rápidos». Cuánto es lo normal lo dice el «Asistente IA»."],
        ["Un cliente espera un repuesto", "En su trabajo dice si está por pedir, pedido o en camino. Al armar el pedido, sale primero."],
        ["Es de AliExpress", "Se pide en su campaña, con cupón: su pedido dice qué días. La caja entra igual, y ya está pagada."],
        ["Estoy con el celular", "«Hoy» y la caja son los mismos. Su chat está en «Mensajes», «Proveedores»."],
      ];
      return `<div class="sheet-in"><div class="box"${I(0)}><ul class="cases anchos">${c.map((x) => `<li><b>${x[0]}</b><span>${x[1]}</span></li>`).join("")}</ul></div></div>`;
    },
    resumen: () => {
      const r = [
        ["1", "A quién pedirle", "Lo dice «Hoy»."], ["2", "Cuánto es, y si cabe", "En lo que queda del mes."], ["3", "Cantidad y medida", "Una por una."],
        ["4", "El pedido, en su chat", "Se lee y se envía."], ["", "El ERP lee la cotización", ""], ["5", "Lo que no aparece", "Se pregunta."],
        ["6", "Qué viene, y cuándo", "En Compras."], ["7", "Se abre y se cuenta", "Con la factura al lado."],
        ["8", "«Ingresar»", "Apenas llega."], ["9", "Se marca lo que venía", ""], ["10", "El número y el total", "Los del papel."],
        ["11", "Si venían menos", "¿Las cobraron?"], ["12", "Ingresada", "Y al estante."], ["", "Entran la compra, su pago y el stock", ""],
        ["13", "Lo cobrado que no venía", "Se le escribe."], ["14", "«Nos debe»", "Hasta que la mande."],
      ];
      return `<div class="sheet-in"><div class="box"${I(0)}><ol class="chain dos">${r.map((x, i) => `<li${I(i * 0.5 + 1)}><span class="ic ${/^\d+$/.test(x[0]) ? "p" : ""}">${parseInt(x[0], 10) || ICON.tick}</span><span><b>${x[1]}</b>${x[2] ? `<small>${x[2]}</small>` : ""}</span></li>`).join("")}</ol>
        <div class="legend"><span><i class="sw" style="background:var(--mark)"></i> Una persona</span><span><i class="sw" style="background:var(--auto)"></i> Solo</span></div></div></div>`;
    },
  };
