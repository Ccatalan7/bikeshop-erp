# La ficha técnica de un producto

Rehecho el 2026-12-23. Lo de antes (el diseño de septiembre, la matriz por familia y el plan de
implementación) está en [docs/archive/2026-12](../archive/2026-12/) y es historia: si contradice
esto, manda esto.

La ficha contesta una pregunta de mesón: **¿calza?** El 23-dic un cliente preguntó si un adaptador
era IS y la ficha no lo decía, con 1.399 campos repartidos en 107 fichas. Una ficha larga que nadie
llena vale menos que una corta que dice lo que decide.

## 1. De qué está hecha

| Pieza | Qué es |
|---|---|
| `spec_templates` | Una ficha por clase de pieza (107). La clase sale de la categoría (`category_tech_mappings`) o de `products.spec_template_id`, que manda |
| `spec_template_fields` | Qué campos tiene y en qué orden. `store_highlight` del 1 al 9 marca los que deciden: son los que se muestran primero en el panel, la venta y la tienda, también cuando faltan |
| `spec_definitions` | El vocabulario: qué se puede decir de una pieza, su tipo y su unidad |
| `spec_definition_values` | Las opciones. `label` es el valor que usan las reglas y **no se cambia**; `display_label` es lo que se lee; `reading_terms`, cómo lo dice un nombre de producto |
| `spec_facts` | El dato de un producto, con su origen y si alguien lo confirmó |
| `spec_facts_archive` | Lo que se sacó de una ficha, con su valor y la razón. Un dato nunca se borra |

`spec_templates.form_contract` dice cómo se comporta cada campo:

- `roles`: `primary` va en «Lo principal»; `measurement`, en «Otros datos», plegado mientras esté vacío.
- `labels`: cómo se pregunta en esa ficha («Va en un cuadro u horquilla», no «frame_mount»).
- `allowed_when` y `required_when`: cuándo existe y cuándo decide. Una manilla izquierda pide platos;
  una derecha, piñones; un par, los dos.
- `allowed_options`: las opciones que tienen sentido en esa ficha. **También las de un número:** el diámetro de una
  llanta se elige entre los que existen.

`spec_definitions.validation_rules` dice cómo es un valor posible: `min` y `max` en un número; `pattern` y `example` en un
texto que es una medida («54-622»); `cells`, lo mismo para las celdas de una tabla.

Cambiar el contrato sube `contract_version` solo. Quien tenía la ficha abierta la recarga.

## 2. Qué merece un campo

1. **Decide algo.** Si calza, si se compra ese y no otro, o cómo se busca. Se nombra quién lo lee: el
   panel, la tienda, «¿calza?», el asistente, el comprador. Si no lo lee nadie, no entra.
2. **Es de la pieza**, no de la bici donde va ni del proveedor.
3. **Cabe en un dato.** Una tabla se justifica sólo si la pieza de verdad viene en varias
   combinaciones (una cámara que sirve en dos aros). De 150 tablas había 120 vacías, y casi todas
   las llenas tenían una fila.
4. **Lo principal no pasa de ocho.** Lo que no decide es opcional.
5. **Está en palabras de acá.** [Vocabulario](chilean-bicycle-language.md), con su prueba
   (`chilean_words_contract_test.dart`).
6. **Lo que no se sabe queda vacío.** «Desconocido» no es una opción.
7. **Una medida se elige, no se escribe** (dueño, 2027-01-01: «una cámara no puede ser 27.6 por ejemplo»). Si es de las que
   se fabrican en pocos valores, va con lista; si puede ser cualquiera, con límites; si tiene una forma, con ejemplo. Un
   número que decide sin ninguna de las tres no pasa la prueba. Un código o una nota siguen siendo texto: cerrarlos
   obligaría a un cambio por cada producto nuevo.
8. **Los dos lados de una unión usan la misma lista.** Llanta, neumático, rueda, horquilla y cámara dicen el diámetro
   igual; por eso se pueden comparar sin adivinar.

## 3. Qué dato manda

De más a menos: lo que escribió o confirmó una persona (`mechanic`, `confirmed`), lo investigado
(`research`), lo que dice el nombre (`name_reading`) o el proveedor (`supplier_text`), y lo leído por
el sistema (`inferred`). Uno de abajo nunca pisa a uno de arriba. En pantalla se ve de dónde salió.

Todo valor pasa por `record_product_spec_value_internal` (del servidor) o por
`save_product_with_specs_v1` (de la app): los dos revisan contra la misma ficha.

## 4. La lectura automática

Al crear un producto, Claude lee su nombre, su descripción y su foto y llena la ficha
(`20261223530000`). También cuando cambian el nombre o la clase, o cuando aparece la primera foto, y
con «Leer ficha» en el editor.

- **Qué se manda:** el producto y los campos de su ficha. Ni costo, ni proveedor, ni stock.
- **Qué se escribe:** sólo lo que dice que es seguro, con origen `inferred`. Lo probable queda en la
  lectura y no en la ficha. El modelo se anota donde nadie lo había escrito (`20261223550000`).
- **Qué se avisa:** lo que haría vender otra cosa. La foto de un motor de 115 en uno que dice 118;
  una llanta «27,5» con la etiqueta 622. Los que tienen stock se juntan en **«Mirar en la bodega»**
  (`/inventory/products/to-look-at`), por lugar, con «Listo» que se puede deshacer.
- **La ficha equivocada se corrige sola** (`20261223570000`): si la lectura dice que es otra clase y
  nadie había elegido la ficha ni escrito en ella, el producto pasa a la suya y se vuelve a leer. Si
  una persona ya la tocó, sólo se avisa.
- **Nunca frena un guardado** (`20261223540000`): si entre abrir y guardar sólo hubo lecturas, lo
  leído se suma y manda la persona.
- **Límites:** 12 por minuto y 150 al día de las que entran solas. El interruptor es
  `company_settings.product_sheet_reader`. El modelo lo dice la base (`product_sheet_read` en
  `claude_model_routes`). Cuesta unos 2 centavos de dólar por producto en tanda y 3 suelta.

Código: `supabase/functions/product-sheet-read`, `_shared/product_sheet_read.ts`; la fila es
`product_sheet_reads`.

## 5. Ojo crítico

Una ficha llena no es una ficha cierta. El dueño, el 2026-12-23: «mantengan un ojo crítico con
respecto a las fichas que ya existen… sobre todo cuando hayan cambios de modelo a modelos
superiores».

- **Medir a ciegas.** `product_sheet_reads` con `mode = 'try'` lee sin ver lo escrito y no guarda. Se
  compara con lo que hay: el 23-dic, de 129 datos de los que Opus 5.6 estaba seguro, 123 eran iguales
  y 3 chocaban de verdad. Un modelo nuevo se mide así antes de cambiarlo.
- **Lo que choca se mira con la foto**, uno por uno. Lo que la foto resuelve se corrige; lo que hay
  que medir va a «Mirar en la bodega».
- **Un error repetido es una regla mala.** «Para apernar» se leía como «con uña» en seis cambios, y
  es al revés: lo dicen el código de Shimano y tres fotos (`20261223590000`). Se corrige la regla y
  después los productos.

## 6. Cómo se cambia

1. Leer la página de la pieza en el [wiki de compatibilidad](../wiki/compatibilidad/index.md) y los
   datos reales.
2. Una migración que dice sólo lo que cambia, con dos funciones: `spec_definitions_adjust_internal_v1` (un campo: sus
   opciones, sus límites, un texto que pasa a lista con la traducción de cada dato en uso) y
   `spec_sheets_adjust_internal_v1` (una ficha: qué sale, qué entra, qué se elige de una lista y qué decide, en orden).
   Lo que sale se archiva; un dato sin traducción frena el cambio entero. Se ensaya con `begin … rollback` en producción
   contando los datos antes y después, y mirando qué conceptos de compra cambian.
3. Pruebas: `sheets_that_can_be_filled.sql`, `a_product_reads_its_sheet.sql`,
   `a_product_finds_its_sheet.sql`, `a_reading_never_blocks_a_save.sql`, `a_measure_comes_from_its_list.sql`,
   `product_spec_contract.sql` y las de la pieza.
4. Corregir la página del wiki en la misma tarea.

## 7. Quién la lee

Todos por `product_sheet_rows_internal_v1` o por `get_product_spec_contexts_v1`, nunca directo:
el panel del producto y la venta (`ProductSheetBlock`), el editor (`ProductFormPage`, pestaña «Ficha
técnica»), la tienda, el asistente, los cambios de parte de una bici y el motor de compatibilidad
([Master Schema §6](../../BIKE_WORKSHOP_MASTER_SCHEMA.md)).
