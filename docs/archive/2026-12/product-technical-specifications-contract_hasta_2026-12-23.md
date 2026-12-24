# Arquitectura de fichas técnicas ligadas a identidad y compatibilidad

Actualización 15 de septiembre, 05:53 UTC: **68 plantillas nuevas del plan y cinco
reemplazos originales (kit, pinza, pastilla, rotor y maneta) publicados; 32 reemplazos originales
pendientes.** Además se publicó `component_set`, fuera del plan inicial de 105.
Once plantillas permiten fichas por pieza. Se aplicaron y verificaron 720
asignaciones; quedan 26 registros sin ficha (nueve no materiales y diecisiete
por resolver).
La salida pública omite observaciones raíz `inferred/confirmed=false` desde
`20260915034000`, sin modificar hechos ni lectores internos. Los demás orígenes
conservan su política; no es aún el contrato epistemológico completo.
Saneamiento transversal y llenado abiertos; cero productos rellenados. Evidencia:
[checkpoint global](../development/product-specs-research-2026-09-05/global-audit-and-sanitation-2026-09-06.md).

Diseño: 2026-09-05 (America/Los_Angeles). Actualización: 2026-09-07.
Estado: **base transversal implementada; cobertura mecánica por familias en
desarrollo**. El servidor aplica el motor hasta `20260907026000`.
macOS177 y Android65 están publicados; después se incorporaron
[12 plantillas no motrices](../development/product-specs-research-2026-09-05/non-drivetrain-publication-integration-2026-09-07.md)
con `20260907222000` y [14 de movilidad/accesorios](../development/product-specs-research-2026-09-05/mobility-accessories-integration-2026-09-07.md)
con `20260907233000`, y [10 de puntos de contacto](../development/product-specs-research-2026-09-05/contact-points-integration-2026-09-07.md)
con `20260907235000`, y [9 de piezas de rueda](../development/product-specs-research-2026-09-05/wheel-small-parts-integration-2026-09-07.md)
con `20260908001000`, y [4 de suspensión/dirección](../development/product-specs-research-2026-09-05/suspension-headset-parts-integration-2026-09-07.md)
con `20260908011000`, [4 de transmisión pequeña](../development/product-specs-research-2026-09-05/drivetrain-small-parts-integration-2026-09-07.md)
con `20260908013000` y [4 de cables de mando](../development/product-specs-research-2026-09-05/control-cable-parts-integration-2026-09-07.md)
con `20260908022000`: 57 nuevas en aquel checkpoint. Hidráulica, adaptadores,
ensamblajes y mando combinado completaron después las 68 nuevas; véase el
checkpoint global. De las 37 iniciales, kit, pinza, pastilla, rotor y maneta tienen
reemplazos publicados; las 32 restantes siguen pendientes. `20260915043000`
conservó los datos de 82 productos; los 17 valores retirados siguen en legacy.
`20260915054000` conserva los datos de las 18 manetas y separa montaje externo
de expansor, cable anclado de pasante, e hidráulica principal de auxiliar.
Los cuatro formularios de freno se probaron en escritorio con borradores
descartados y lectura autenticada intacta; teléfono/embebido siguen pendientes.
La corrección del consumidor de criterios de compras está probada en código
y requiere próxima distribución; no se atribuye al binario ya publicado.
El saneamiento global y el llenado siguen pendientes. Los apartados de diseño
e inventario inicial de este documento no son el estado actual de despliegue.

La [evidencia de implementación](../development/product-specs-research-2026-09-05/implementation-result.md)
separa lo entregado de este diseño objetivo: identidad/variante explícita,
referencias con fuente, requisitos de tres estados, conservación del borrador,
validación en servidor y guardado atómico. Las 37 plantillas iniciales usan la base;
las tres referencias iniciales son cadenas KMC exactas. Esto no certifica todos
los modelos de las 36 familias ni implementa todavía cada relación/adaptador
descrito abajo. Los conteos y defectos de §3 son la auditoría previa al cambio.

La [segunda entrega de cadenas/conectores](../development/product-specs-research-2026-09-05/chain-connector-implementation-2026-09-06.md)
aplica `20260906103000`: anatomía del conector, modelos de cadena objetivo,
reutilización/sentido con fuente, conteos enteros positivos y ocho ediciones OEM
adicionales. Vincular una referencia conserva también la procedencia de hechos
manuales iguales y la evidencia independiente del operador; desvincular sólo
retira lo automático. El motor de conectores pide la identidad de la cadena
instalada y no compara su clase con el número de piñones de la bicicleta.
El [llenado completo por Codex y Claude](../development/product-specs-research-2026-09-05/catalog-fill-execution-plan-2026-09-06.md)
está preparado con auditoría/cola; todavía no se aplicaron lotes de productos.

La [auditoría global y saneamiento](../development/product-specs-research-2026-09-05/global-audit-and-sanitation-2026-09-06.md)
cubre los 1.664 registros, las 136 definiciones y 280 usos de campo.
`20260906150000` está desplegada: 35 dominios numéricos corregidos sin modificar
hechos de productos. El contrato `20260906160000` también está desplegado:
`products.spec_template_id` posee la clase técnica y la categoría es su
respaldo. Todos los consumidores deben resolver esa asignación; los hechos
fuera de la nueva ficha siguen disponibles para revisión, excluidos de sus
filtros técnicos y compatibilidad. Ningún conteo de plantillas equivale a
aprobación mecánica de familias ni adelanta el llenado antes del saneamiento global.

Entrada: screenshots del editor de cadenas y petición del dueño de estudiar
bicicleta, conservar el aprendizaje y diseñar las fichas para todas las familias.
Fuentes base: [Sheldon Brown](https://www.sheldonbrown.com/) y
[Park Tool](https://www.parktool.com/en-us/blog/repair-help), desarrolladas en la
[base de conocimiento](bicycle-compatibility-knowledge.md). El screenshot de
otra conversación es contexto visual, no instrucciones ni autorización de
colaboración.

## 1. Decisión principal

La ficha describe **una referencia de producto**, sus interfaces físicas y las
combinaciones que esa referencia admite. No se construye combinando libremente
etiquetas de marcas, perfiles y medidas.

El orden de captura será **tipo de pieza → identidad/variante → construcción e
interfaces → propiedades dependientes → compatibilidades documentadas**.
Si el modelo no está identificado, se permite avanzar con observaciones
parciales. La ausencia de un catálogo del fabricante no impide dar de alta o
vender un producto; sí impide presentar compatibilidad no demostrada como cierta.

La arquitectura combina tres mecanismos:

1. Identidad y referencias con procedencia, para conocer qué producto es.
2. Prerrequisitos y restricciones compartidos, para impedir afirmaciones
   contradictorias y pedir las siguientes decisiones útiles.
3. Relaciones de compatibilidad contextualizadas, para evaluar un montaje
   completo y sus adaptadores sin inventar el cruce de listas independientes.

## 2. Qué está mal en el ejemplo de cadenas

Que la marca sea KMC no excluye compatibilidad Shimano/SRAM/Campagnolo. KMC
publica esa compatibilidad para X8; la X8 Silver/Grey europea declara 6/7/8 y
3/32″. Para esa referencia, 11/128″ sería un conflicto con su identidad técnica.
Los screenshots no muestran un modelo suficiente para adjudicarle esa ficha
específica. La verificación posterior en la app identificó HV408 en el nombre,
con el campo de modelo vacío: no se le asignaron las propiedades de X8.
[KMC X8 USA](https://kmcchain.us/products/x8),
[KMC X8 Europe](https://www.kmcchain.eu/products/x8-silver-grey).

Los defectos semánticos visibles son:

- «Ecosistema principal» obliga a escoger un dueño técnico singular donde
  puede existir compatibilidad entre sistemas sin dueño singular.
- «Perfil Campagnolo» mezcla marca y perfil físico sin generación ni evidencia.
- Los campos de velocidades y sistemas no conservan qué velocidades aplican
  a cada sistema. Su producto cartesiano introduce afirmaciones nuevas.
- Un ancho utilizado para sugerir velocidades termina pareciendo una
  certificación del fabricante. La medición y la declaración no son equivalentes.
- «Incluye eslabón rápido = falso» debe distinguirse de «no se ha confirmado».

No sustituir esto por la regla «KMC sólo admite KMC» ni por «toda cadena
estrecha sirve en 9/10/11». Una KMC eGlide admite esas velocidades **en
LINKGLIDE**. [KMC eGlide](https://kmcchain.us/products/eglide).

## 3. Lo que ya existe y se reutiliza

Auditoría de sólo lectura, 2026-09-05 (PDT); HEAD observado
`71926a11`, rama `smartpegas1.0`, checkout compartido con cambios ajenos.
Los conteos y archivos reproducibles están en
[evidencia de la auditoría](../development/product-specs-research-2026-09-05/README.md).

| Límite actual | Hallazgo verificado | Consecuencia para el diseño |
|---|---|---|
| Catálogo de plantillas | 37 plantillas activas, 36 familias, 241 campos | Ampliar el backbone existente; no crear formularios independientes |
| Reglas declarativas | 22 campos con `option_rules`, todos en cuatro plantillas de pedalier; 30 con visibilidad | Las reglas de otras familias no están centralizadas allí; cero reglas declarativas no significa cero lógica Flutter |
| Catálogo Viñabike | 137 categorías activas, 112 hojas; 72 hojas sin plantilla activa directa | Separar categorías contenedoras, servicios, productos simples y familias técnicas; no etiquetar las 72 como errores de catálogo |
| Persistencia | `spec_facts` + `spec_fact_values` + `spec_definition_values`; `product_spec_values` es espejo | Mantener hechos normalizados como autoridad y evitar otro almacén de ficha paralelo |
| Guardado | `save_product_spec_facts_v1(uuid,uuid[],jsonb)` usa tenant y bloqueo de producto | Conservar esos límites, agregar revisión y validación del agregado |
| Validación servidor inspeccionada | Forma, cardinalidad y rechazo de etiquetas amplias en dos campos; no evalúa el conjunto de reglas de plantilla | El servidor necesita resolver plantilla, identidad y restricciones, también para OCR/importaciones/API |
| Cliente | Inferencia y restricciones de transmisión en `drivetrain_canonical_data.dart`; reglas JSON en `SpecTemplateField` | Sustituir duplicación gradual por un contrato versionado común |

**Una regla del servidor lee la ficha con el lector de la app (2026-09-28).**
Lo que la app muestra sale de `get_product_spec_contexts_v1`, que resuelve la
plantilla vigente del producto (`product_spec_bindings_internal_v1`, activa) y
lee sus hechos con `spec_active_product_values_internal_v1`: los de `spec_facts`
de esa plantilla, sin los campos `legacy`. Una regla SQL que decide con la
ficha de un producto usa ese mismo camino, no `product_spec_values`. El primer
consumidor es el cambio de partes (`product_bike_fact_spec_value_internal`,
`20260928100000`): en producción da 180 para el RT56 de 180 y coincide con el
espejo en los 16 rotores con diámetro; el diámetro retirado
`rotor_diameter_mm` (guarda pares como 180/160) no entra. La base local no trae
ese motor: el pgTAP reemplaza el lector dentro de su transacción y el lector
real se prueba con el read-back contra producción.

Desde `20260928110000` (local) el lector es
`product_bike_fact_spec_internal`: además del valor da la familia del producto
(`template_key` de su plantilla) y si ese hecho está **verificado**
(`spec_facts.confirmed`). Un dato sin verificar —hoy los 4.604 hechos de
productos: texto de proveedor, importación, investigación o lectura del
nombre— entra a la ficha de la bici **declarado**, nunca confirmado. La
familia decide qué fila de la relación usa el producto: un neumático y una
llanta dicen los dos `bead_seat_diameter_mm`, y sólo el neumático proyecta el
BSD de su rueda. `get_product_spec_contexts_v1` no entrega la verificación; la
app muestra la regla, no el caso.

Desde `20260928120000` (local) una fila de la relación también traduce un
valor de opción a un código de la ficha de la bici (`value_map`: las estrías
del cassette → el driver), dice lo que asegura la familia del producto
(`spec_key = '_family'`, `constant_value`: un piñón de rosca es rueda libre)
sólo si el producto cumple una condición (`product_condition`: dos o más
coronas), o sólo revisa (`on_mismatch = 'check'`: los piñones contra la
transmisión). Lo que dice la familia nunca es un dato verificado. Hueco del
catálogo que esto deja a la vista: la plantilla `freewheel` no tiene un campo
de interfaz, y sus piñones de una corona (8 de 29) no dicen si son libres o
fijos; tampoco lo dicen 13 de 32 cassettes sin estrías.

Desde `20260928130000` (local) `product_condition` también puede pedir que un
campo de opción diga uno de ciertos textos, con o sin permiso para que no lo
diga (`{spec_key, values, missing_ok}`: una maza «Trasera», «Universal» o sin
posición). La maza usa `hub_package_position`, `hub_drive_receiver_kind`
(sólo rueda libre, driver BMX y rosca de fijo tienen código; «Núcleo de
cassette» no dice su estriado), `rotor_mount_type` y `spoke_hole_count` (sólo
se revisa). `hub_old_mm` y el eje de la maza no pasan a la ficha: son del
cuadro. Huecos que deja a la vista: 1 de 52 mazas dice su anclaje, 9 su
núcleo, ninguna está verificada; ningún rotor guarda el material de su
araña (el SM-RTAD05 depende de él).

Desde `20260928140000` (local) la llanta (plantilla `rim`) usa
`spoke_hole_count` (las 44 llantas lo dicen: 28, 32 o 36) y
`bead_seat_diameter_mm` sólo cuando su ficha técnica lo dice (9 de 44 el
2026-09-28: 559, 584, 622); el `wheel_size` de la plantilla y la pulgada del
nombre («29x32H», «26x1,75») nunca se leen como BSD. El campo `spoke_holes`
(opción 24–40) duplica `spoke_hole_count` y ningún producto lo usa: no entra
en la relación. Huecos que deja a la vista: 35 llantas sin BSD, 5 con ETRTO
(`rim_etrto`, que ya dice el BSD: «622x19TC»), ninguna posición (la rueda la
elige el mecánico) y ninguna verificada.

La sonda local del resolvedor reprodujo un estado internamente contradictorio:
con 11/128 y ancho externo 7,1, ofrece 6/7/8; conserva Campagnolo como única
opción de perfil y a la vez excluye 7,1 de los anchos ofrecidos. Es evidencia
del resolvedor, **no** una prueba de guardado ni una reproducción de toda la UI.

Otros límites que la migración debe resolver:

- `SpecTemplateField` trata un operador desconocido como verdadero y normaliza
  listas mediante texto; no tiene semántica declarativa suficiente para tuplas.
- El formulario continúa si `allowedOptions` es vacío, aunque un conjunto
  vacío debería representar conflicto; además elimina valores ocultos o no
  permitidos en una pasada, lo que puede dejar dependencias por reevaluar.
- Las opciones vuelven a serializarse por etiqueta aunque ya existen IDs de
  vocabulario. La RPC omite etiquetas que no encuentra mediante un join.
- Un error al cargar hechos devuelve `{}`; un error de plantilla devuelve
  `null`. No deben transformarse en ficha vacía editable.
- El producto se guarda antes de la ficha en dos operaciones. La transacción
  actual de specs no vuelve atómico el guardado completo del producto.

## 4. Modelo semántico

| Concepto | Contenido | Lo que no permite deducir |
|---|---|---|
| Identidad comercial | Fabricante/marca declarada, modelo, MPN, GTIN, variante, presentación | Compatibilidad por marca, autenticidad por coincidencia de texto |
| Familia técnica | Tipo y función de pieza: cadena, cassette, espaciador, etc. | Modelo exacto ni prestaciones por categoría comercial |
| Propiedad intrínseca | Material, ancho interior, longitud de pasador, diámetro, lado, montaje | Aprobación del conjunto donde se pretende instalar |
| Capacidad declarada | Una referencia admite determinado conjunto/rango según evidencia | Todas las combinaciones de varios conjuntos de opciones |
| Interfaz | Superficie o conexión: cassette–núcleo, cadena–dentado, cuadro–pedalier | Compatibilidad con una bicicleta entera |
| Contexto de montaje | Componente objetivo, posición, configuración, adaptadores y límites | Identidad de la pieza que se vende |
| Evidencia | Publicación, etiqueta, medición o confirmación, con alcance y revisión | Certeza más fuerte que la que expresa la fuente |
| Estado de taller | Desgaste, pieza instalada, longitud recortada, intervención | Especificación de todas las unidades nuevas del producto |

Un mismo modelo puede tener variantes incompatibles. Una variante técnica puede
ofrecer distintos packs: no confundir cantidad de artículos, cantidad de
eslabones suministrados y longitud instalada. No poner la cantidad de compra
en la identidad del producto. Se conserva el contrato
[identidad versus fitment](product-identity-matching-contract.md).

### 4.1 Enlace a la identidad

Reutilizar `products`, sus identificadores y el resolvedor de identidad. Añadir
una vinculación explícita a una **revisión de variante técnica** cuando exista
evidencia suficiente. No deducir ese enlace silenciosamente del nombre o marca.

El catálogo de referencias del fabricante se distingue del inventario del
tenant: puede contener piezas OEM/no vendibles. Sus afirmaciones son evidencia
de referencia; los `spec_facts` del producto siguen siendo la verdad aceptada
local. Cada hecho heredado conserva la revisión de referencia que lo respalda.
Una corrección del catálogo genera una propuesta de actualización; no cambia
los productos o bicicletas ya confirmados durante una lectura.

Estados de identidad: `unresolved`, `family_known`, `model_resolved`,
`variant_resolved`, `conflicting`. Una identidad sin modelo puede tener una
medida confirmada; una identidad exacta puede carecer de datos de compatibilidad.
No colapsar ambas cosas en un porcentaje de «ficha completa».

### 4.2 Valor, procedencia y estado son dimensiones distintas

Extender el backbone, sin reutilizar el booleano `confirmed` para todo:

- Valor tipado: escalar, conjunto discreto, intervalo con inclusividad, rango
  de aplicación o tupla. Los rangos aplicables no son tolerancias de medición.
- Estado epistemológico: `unknown`, `asserted`, `verified`, `conflicting`.
- Aplicabilidad: `applicable`, `not_applicable`, `undetermined`.
- Procedencia: fabricante, etiqueta, medición, mecánico, importación o lectura
  asistida; incluye autor, fecha y referencia. Manual no equivale a verificado.
- Medición: dimensión observada, unidad, nominal/medido y tolerancia/método.
- Versión: revisión de ficha, referencia y paquete de reglas utilizado.

Los booleanos nuevos admiten desconocido. `false`, `0`, vacío, desconocido y
no aplica tienen significados diferentes. Un `is_set` no acepta «desconocido»
como prerrequisito confirmado.

**Un texto libre no habilita ni bloquea otro dato (dueño, 2026-10-01;
migración 20261002090000).** «Fuente del dato» (`spec_evidence_source`) es una
nota privada: el envase, manual o enlace que se revisó. Los compiladores de
catálogos de investigación (`scripts/inventory/compile_*.py`, 2026-09-07→16)
la pusieron como prerrequisito de casi cada campo, y 57 de las 107 fichas
activas la heredaron. El editor deshabilitaba entonces las velocidades, el
ancho o los eslabones de una cadena hasta llenar un texto que se pide al
final, y los valores leídos del nombre quedaban congelados. El dueño no pudo
entender la ficha («what the fuck is "se desbloquea cuando llenes la fuente
del dato"?»).

La auditoría de las 107 fichas encontró la misma forma en ocho más: un texto
libre sobre cómo se midió bloqueaba la medida misma. «Cómo se midió el ERD»
bloqueaba el ERD de un aro, y «Documento OEM de cotas» bloqueaba el largo de
un poste. Además, seis fichas exigían la fuente. La regla es una:

- un campo de texto libre (la fuente, una nota, un código) nunca es
  prerrequisito, porque no se puede comprobar y como condición sólo obliga a
  escribir algo;
- la fuente es opcional;
- un prerrequisito tipado se conserva: la presentación de un freno, el tipo de
  conector, la rosca de un perno (30 aristas en 11 fichas ese día).

Quién la hace cumplir:

- la migración quitó 222 aristas de la fuente y 15 de notas de medición;
- `SpecTemplate.prerequisitesFor` ignora los textos libres y `requiredFor`
  trata la fuente como opcional, así que una app nueva funciona contra un
  contrato viejo;
- el disparador diferido `spec_template_note_prerequisite_guard`, sobre fichas
  y sus campos, rechaza con `23514` la ficha que vuelva a publicarlo;
- `validate_contract`, el validador común de los compiladores, también lo
  rechaza.

Los compiladores históricos siguen escribiendo la arista y no se reescriben:
son generadores de un solo uso cuyas migraciones ya corrieron. Uno que se
vuelva a correr falla en el validador con el nombre del campo.

**Precisión de comparación, 2026-09-08:** compartir unidad no autoriza una
desigualdad. El volumen vendido de un envase y la dosis de una aplicación son
dos cantidades distintas: una aplicación puede consumir varios envases.
Tampoco se ordenan entre sí el bisel de una pieza y su ángulo interno de
rodadura, ni una presión de ensayo y una presión de uso. Primero se identifica
qué mide cada campo y a qué pieza, aplicación o ensayo pertenece; después se
define la comparación que la fuente realmente exige. Una prueba que rechaza
el caso válido no vuelve correcta la regla porque detecte sus mutaciones.

### 4.3 Compatibilidad como relaciones y recetas de conjunto

Una afirmación lleva `subject_variant`, `target_interface/model`, relación,
condiciones, exclusiones, evidencia y revisión. Las condiciones de una fila
se cumplen juntas (AND); las filas representan alternativas (OR).

Ejemplo conceptual para eGlide, derivado de K04:

```json
{
  "subject": {"manufacturer": "KMC", "model": "eGlide"},
  "relation": "supports_drivetrain",
  "alternatives": [
    {"system": "shimano_linkglide", "rear_sprocket_counts": [9, 10, 11]}
  ],
  "evidence": "K04",
  "scope": "manufacturer_declared"
}
```

Estos códigos ilustran el contrato, **no** son IDs/valores para insertar en
producción. «Shimano, SRAM, Campagnolo» como etiquetas de resumen se deriva
de relaciones concretas; nunca genera relaciones nuevas.

Un montaje puede requerir más de dos piezas: cambio, cassette, cadena, plato,
cuadro y control. Las compatibilidades por pares no garantizan el conjunto;
usar una receta con todos los participantes cuando la fuente lo exige.
La relación no es necesariamente simétrica ni transitiva. Los adaptadores son
participantes con identidad, dirección, condiciones y disponibilidad; no un
booleano «con adaptador».

### 4.4 Ficha de una pieza incluida (framework publicado, 2026-09-14)

El framework se aplicó y verificó en producción mediante
`20260914213000_product_spec_member_profiles`, sin habilitar colecciones ni
rellenar productos. El editor está conectado localmente a la lectura v3 y al
guardado atómico v2; revisión independiente cerrada y 95 pruebas focales pasando.
Los errores por pieza y la conservación legacy tipada están publicados. La
app real conservó y descartó correctamente un borrador raíz en ancho compacto;
el 15-09 se habilitaron nueve colecciones mediante `20260915004000`, con
revisión independiente y verificación productiva. Sus 68 productos conservaron
todos los datos. La ficha propia de un soporte incluido en una luz se probó
en la app real y el borrador se descartó, con lectura posterior intacta.
El 15-09 también se comprobó la ficha del soporte en compacto 430×940, con
restauración de ventana, descarte y lectura autenticada sin cambios. Los nombres
de familia respetan el tenant y no alteran claves ni opciones permitidas; una
etiqueta ausente no retira la familia y su carga fallida no bloquea el editor.
Siguen pendientes la interacción embebida y las familias excluidas.
El kit de transmisión se añadió como décima colección mediante `20260915023000`: 
once campos reales a legacy, fuente preservada y `kit_members` compartido,
con seis lecturas autenticadas intactas y descarte comprobado del editor real.
Los tres prototipos nunca publicados siguen ausentes. Quedan 36 reemplazos
originales y la auditoría global; esta publicación no rellena productos.

Una pieza incluida en un kit puede usar la ficha completa de su familia sin
existir como producto de inventario. Su cabecera identifica producto, definición
de la colección padre y fila concreta, además de plantilla y referencia OEM
opcional. Sus hechos siguen en `spec_facts`, con `subject_type=product` y
`subject_scope=member:<UUID de perfil>`. Ningún lector puede fusionarlos con los
hechos de la raíz ni de otra pieza. La clave de familia de la fila resuelve una
plantilla; su `technical_family`, que puede ser diferente, gobierna referencias.

El límite es un nivel de perfiles: la cabecera sólo apunta a una colección de
la raíz, habilitada mediante `form_contract.member_profiles`. La ficha de la
pieza conserva sus tablas intrínsecas y campos `contents`, porque quitarlos
rompe los prerrequisitos de la propia familia. Cantidad de paquetes, unidades y
piezas no se convierten entre sí por inferencia.

Quitar/reclasificar una pieza exige archivar explícitamente su perfil,
conservando hechos y lecturas. Un cliente anterior conserva los perfiles
omitidos y rechaza cambios que los dejen huérfanos. Identificar un vacío con
fuente y volver a vincular a una fila expresamente elegida de igual identidad
son operaciones distintas de sustituir identidad conocida; quedan auditadas.
La referencia OEM nunca se deduce del texto ni se copia desde otro producto.

Las colecciones declaran las claves `identity_brand` e `identity_model`, aunque
el valor todavía sea desconocido. Así, vínculo, formulario y referencia usan
la misma identidad. La asignación de categoría también pertenece al grafo:
no puede retirar o sustituir la ficha padre dejando perfiles activos inválidos.
Su cambio se coordina con altas y ediciones de componentes incluso si la
transacción comenzó antes de que existieran. El historial de vínculos conserva
actor y estados; actualizarlo o borrarlo se rechaza, también en rutas privadas.

El guardado agregado v2 protege raíz y miembros con una revisión y recibo común;
los lectores de edición/investigación mantienen la misma instantánea y separan
activos de archivados. Esto no certifica ajuste entre piezas. Estado de
implementación, pruebas y límites en
`docs/development/product-specs-research-2026-09-05/member-profiles-integration-2026-09-14.md`.
No hay activación de familias ni llenado mediante esta propuesta todavía.

## 5. Prerrequisitos y motor de restricciones

No existe una jerarquía universal «ecosistema → velocidad → ancho». Cada familia
define sus decisiones iniciales. [Matriz completa](product-spec-family-matrix.md).

```mermaid
flowchart TD
  E[Fuentes y observaciones] --> I[Identidad y variante]
  I --> F[Hechos tipados con procedencia]
  E --> R[Reglas y compatibilidades versionadas]
  F --> V[Evaluador compartido]
  R --> V
  C[Contexto de montaje y adaptadores] --> V
  V --> Q[Siguientes preguntas y opciones]
  V --> X[Conflictos y datos faltantes]
  Q --> D[Borrador del operador]
  D --> S[Validación de servidor]
  R --> S
  S --> P[Hechos aceptados y revisión]
  P --> O[Inventario, compras, taller, IA y tienda]
```

### 5.1 Clases de regla

| Clase | Ejemplo | Efecto |
|---|---|---|
| Prerrequisito | Elegir lado antes de interfaces de maza | Espera una decisión; no infiere respuesta |
| Aplicabilidad | Un conector tiene ficha distinta del pack de cadena | Expone el subconjunto pertinente |
| Derivación cierta | Variante verificada fija una propiedad declarada | Deriva con enlace a sus premisas |
| Restricción física | BSD incompatibles para montaje directo | Descarta ese montaje bajo ese alcance |
| Declaración de fabricante | Cadena y sistema publicados juntos | Habilita la relación concreta |
| Incompatibilidad explícita | Road Flattop con Eagle convencional | Rechaza el conjunto concreto |
| Condición de montaje | XD en XDR necesita espaciador | Retorna requisito, no compatible directo |
| Requisito de evidencia | Manguera de modelo desconocido | Retorna falta de información |

Cada regla debe incluir ID/revisión, familias, participantes, campos leídos,
operador, consecuencia, ámbito, explicación, fuentes, ejemplos positivos,
negativos y desconocidos. Sin fuente suficiente no se activa como afirmación
de compatibilidad. Se permiten restricciones de coherencia del propio esquema
sin fuente externa, identificándolas como invariantes del sistema.

### 5.2 Semántica computacional

- IDs estables para familias, atributos, unidades y valores. Las etiquetas
  españolas son presentación; renombrarlas no cambia una regla.
- Operadores tipados: igualdad, conjuntos `contains_any/contains_all/subset`,
  intervalos, tuplas, condiciones AND/OR, negación explícita y estados de evidencia.
  Rechazar operadores desconocidos al publicar un paquete de reglas.
- Grafo acíclico para **derivaciones**. Las restricciones entre interfaces
  pueden ser bidireccionales: evaluar hasta un punto fijo monótono, con límite
  de iteraciones y diagnóstico si la configuración no converge.
- Intersecar restricciones aplicables; nunca sumar opciones incompatibles.
  `unconstrained`, `allowed(set)` y `contradiction(empty)` son tres resultados
  distintos. Falta de datos no es una intersección vacía.
- No inferir hechos desde un singleton producido por falta de catálogo.
  Sólo una regla de derivación respaldada autoriza rellenar un valor.
- Un conflicto de premisas se propaga como conflicto; no se toma una premisa
  conveniente para «reparar» automáticamente el resto.
- El resultado es determinista para los mismos hechos/contexto/versiones e
  independiente del orden en que se seleccionaron los campos.

La disponibilidad del catálogo no es una restricción física: si no tenemos una
variante cargada, el operador puede documentarla como desconocida/en revisión.
No presentar la lista actual como inventario de todo lo que existe en bicicleta.

**La etiqueta de una opción es su identidad; el operador lee
`display_label` (2026-10-01, migración 20261002100000).** Este documento ya
decía que las etiquetas son presentación. En la base no lo eran del todo:

- las reglas de cada ficha citan la etiqueta;
- el código del taller la compara: «Derailleur», «Single speed / BMX / IGH»,
  «Braze-on» y «One-piece / americano» son constantes de
  `drivetrain_canonical_data.dart`, compartidas con las fichas de bicicleta;
- una app instalada sin actualizar seguiría comparando el texto viejo;
- el recibo de cada lectura del nombre está atado a ese vocabulario.

Por eso cada opción tiene `spec_definition_values.display_label`, el nombre en
español de taller. Lo muestran el editor y la tienda
(`spec_option_display_internal_v1`). La etiqueta, el código, las reglas y los
hechos no cambian. 25 opciones lo recibieron ese día: inglés llano y
etiquetas con códigos de documentos de investigación («… sólo según filas
C-731»). Los nombres de oficio que el taller dice así se quedan («Post
Mount», «Tapered», «Lock-on»).

Cada tabla nombra también sus filas en `validation_rules.row_label`:
«Componente 1», «Circuito 2». Antes 152 de 159 decían «Configuración» para
todo, incluso para los componentes de un freno.

**Un cambio de vocabulario vuelve a juzgar las lecturas del nombre
(2026-10-01, migración 20261002120000).** Una lectura del nombre deja de contar
cuando cambia el vocabulario con que se juzgó su cita: el rótulo del campo, su
descripción, sus opciones o sus términos de lectura (20260906160000). Nadie
las volvía a juzgar. Las pasadas de vocabulario del 2026-09-16→19 dejaron
mudas 292 de 1.709 lecturas, entre ellas 80 cantidades de hoyos de maza y las
20 de «Tipo de transmisión». El editor las mostraba, pero la búsqueda técnica
del asistente de inventario las ignoraba. La función
`spec_rejudge_name_readings_internal_v1()` vuelve a juzgarlas con el mismo
juez del servidor, y 268 volvieron a contar. Las 24 que el juez rechaza siguen
mudas, y está bien: «Trasera» no dice «tiene montaje para piñón». **Toda
pasada de vocabulario la llama al final.** `display_label` no es parte del
vocabulario y no la necesita.

### 5.3 Qué ocurre al cambiar un prerrequisito

Primero se calcula un delta sin guardar: derivaciones caducas, observaciones que
siguen válidas y campos en conflicto. Las derivaciones se invalidan con su
procedencia. Los valores manuales permanecen visibles en el borrador como
conflicto hasta que el operador los corrija, descarte o cambie el contexto.

No borrar silenciosamente. Un campo que dejó de aplicar pero tenía valor
reaparece en el resumen de cambios, con causa y opción de recuperar el borrador.
La cascada completa se valida antes de habilitar la confirmación. Cambiar modelo,
familia, lado, modo o variante ejecuta el mismo procedimiento.

## 6. Contrato de interacción

Dentro de `Ficha técnica`, conservar contexto del producto y organizar:

1. **Identidad técnica**: familia, modelo/referencia, variante y evidencia;
   acción «Identificar desde etiqueta o documento» con propuesta revisable.
2. **Construcción e interfaces**: siguientes decisiones necesarias, luego
   medidas dependientes. Una referencia identificada muestra lo que ya declara.
3. **Compatibilidades**: filas concretas por sistema/modelo y condiciones,
   con qué está confirmado y qué falta. Sin chips de marcas como certificado.
4. **Contenido y propiedades**: cantidad, terminación y prestaciones secundarias.
   El orden exacto responde a la familia, no a las columnas de base de datos.

Mostrar «Confirmado», «Declarado», «Por verificar» o «En conflicto» junto al
dato cuando ayude a decidir. Explicación breve local: «Confirma primero el
montaje»; «Esta referencia declara 3/32″»; «Falta el modelo del cáliper».
Los IDs y versiones viven en detalle técnico, no en el flujo ordinario.

Las opciones incompatibles conocidas se deshabilitan con razón cuando ayudan
a entender el conflicto. Las ajenas a la rama se ocultan si no contienen datos.
Las posibilidades sin evidencia se presentan como pendientes, nunca como
verdes ni como imposibles. Un fallo de carga mantiene el borrador y ofrece
reintentar; no habilita guardar un vacío ficticio.

Desktop puede usar filas compactas y contexto lateral. Tablet y teléfono
recomponen las mismas decisiones, sin perder datos, foco ni acceso a conflictos.
El aspecto lo crea Claude, sin guías de UI (`CLAUDE.md`, «El diseño del ERP:
sin reglas de aspecto», 2026-12-06); lo que sigue obligando es lo funcional:
un error recuperable no borra lo escrito, foco visible, objetivo táctil de 48
y el estado nunca sólo por color.

**Cómo se lee la ficha (2026-10-01, tras «no entiendo nada» del dueño).**
La ficha anterior era ilegible por cuatro causas:

- cada control llevaba su etiqueta de 11 px y un párrafo de ayuda;
- todo iba a ancho completo, así que el paso de una cadena tenía una caja de
  1.300 px;
- las secciones tenían nombres de la base de datos;
- un aviso amarillo con todas las faltas quedaba lejos de los campos.

Lo que se conserva:

- **Una fila por dato** (`ProductSpecFieldRow`). El nombre del dato es el texto
  más fuerte de la fila y va en su propia columna, o arriba del control bajo
  560 px. La explicación va detrás del ícono de información. Bajo el control
  sólo se escribe una nota corta cuando falta algo («Se habilita cuando
  completes «Referencia de medida».») o cuando algo bloquea el guardado. Un valor corto
  (número, opción, sí/no) conserva una caja corta.
- **Secciones por pregunta del operador, en este orden:**
  1. Identificación: nombre, familia y marca, modelo, código y referencia del
     fabricante, y dónde se revisó.
  2. Tipo y construcción.
  3. Medidas.
  4. Qué incluye.
  5. Lo que declara el fabricante.
  6. Datos anteriores por revisar, plegada.
- **Las dependencias se ven.** Un campo que espera a otro va después de él y
  cuelga de él con sangría. Su nota nombra el dato que falta.
- **Un resumen arriba, no un muro.** «Faltan N datos» va con un chip por campo,
  y el chip lleva al campo. Un conflicto que bloquea el guardado es el único
  aviso de peligro.
- **Nada espera algo que está más abajo.** Un campo del que otro depende se
  dibuja en la primera sección de quienes lo esperan (`SpecTemplate.sectionFor`).
  Así «Se vende por» de un puño sube a «Medidas», antes de los largos que
  dependen de él. Antes había 23 esperas así.
- **Cada valor dice de dónde salió**, mientras sigue siendo el guardado.
  Ejemplos: «Leído del nombre del producto», «Del texto del proveedor», «De la
  investigación del catálogo». Lo envía `value_sources` en la misma lectura que
  los valores (20261002110000). De 4.604 hechos, sólo uno lo escribió una
  persona.
- **Una tabla es una lista.** Cada fila se ve en una línea con lo que contiene,
  y la abierta muestra sus datos en grilla: tres por línea en escritorio, dos
  en tableta, uno en teléfono. Antes era una fila a la vez, detrás de un
  desplegable «Configuración 1», con una columna de cajas a ancho completo.
  Hay 159 tablas en las fichas.

## 7. Persistencia y proyecciones

### 7.1 Un único contrato de escritura

Diseñar una revisión del comando de guardado que:

- Resuelva tenant, permisos, familia y plantilla del lado servidor; no confíe
  en la lista de definiciones enviada por el cliente.
- Reciba revisión esperada del producto/ficha, versión de reglas, identidad,
  delta tipado, procedencia y clave de idempotencia.
- Bajo el mismo bloqueo, componga el estado propuesto completo y ejecute las
  restricciones antes de escribir hechos. Versiones obsoletas devuelven un
  conflicto revisable. Serializar no basta para evitar actualización perdida.
- Rechace valores desconocidos y campos ajenos con errores por campo; nunca
  los omita por un join de etiquetas.
- Guarde identidad técnica y hechos como un agregado atómico; mantenga
  espejos, resumen JSON y eventos después de la validación, en la misma
  transacción cuando pertenezcan a la base.
- Audite qué cambió, premisas, evidencia y actor. Mantenga los límites de
  tenant para hechos, referencias privadas, claims y borradores.

Una declaración contradictoria puede conservarse como **borrador/evidencia
en disputa**, pero no ingresar a los hechos aceptados ni salir como compatible.
Los cambios comerciales independientes de un producto legado siguen posibles;
si una operación guarda sólo ese subconjunto, debe ser explícito y atómico,
conservando la última ficha aceptada. Nunca mostrar «todo guardado» tras un
fallo parcial de specs.

Guardar parcialmente una ficha sin contradicciones es válido: «incompleta» no
es «inválida». Confirmar compatibilidad de un montaje exige sus campos críticos.

### 7.2 Piezas lógicas a añadir, no esquema ya existente

| Pieza | Integración prevista |
|---|---|
| Referencias y variantes versionadas | Catálogo no comercial, enlazado a identidad ya existente; reutilizar entidades equivalentes si el inventario de esquema las demuestra |
| Fuentes y afirmaciones de referencia | Registro de evidencia del fabricante/observación con alcance y revisión; no espejo alternativo de hechos del tenant |
| Binding de producto a variante | Vínculo tenant–producto–referencia con procedencia y revisión |
| Paquetes de reglas | Extensión de plantillas/definiciones y relaciones de interfaces, con versiones inmutables publicadas |
| Claims y recetas | Relaciones n-arias para configuraciones admitidas, excluidas o condicionadas |
| Revisión/borrador de ficha | Mantiene observaciones y conflictos fuera de hechos aceptados |
| Resultado de evaluación | Hechos/revisiones/contexto usados, campos faltantes y causas; caché invalidable, no fuente de verdad |

Estos nombres describen responsabilidades, no autorización para crear siete
tablas automáticamente. La implementación inspeccionará constraints/RLS/owners
actuales antes de decidir la migración mínima. No ampliar `spec_facts.subject_type`
para referencias globales sin resolver primero su tenant y alcance.

### 7.3 Todos los consumidores

Inventario, alta masiva, OCR, importación, IA, compras, taller y publicación
consumen el mismo evaluador/revisión. Flutter ofrece respuesta inmediata, pero
no es el único guardián. Los endpoints viejos y escrituras directas necesitan
la misma validación o un retiro explícito de permisos después de migrarlos.

La IA extrae afirmaciones candidatas y busca fuentes; no inventa IDs, deduce
perfil por marca ni crea compatibilidades por similitud. Una lectura del nombre
conserva su recibo y menor autoridad. Identidad igual no implica montaje igual;
montaje compatible no implica producto duplicado.

`bike_profiles` conserva lo instalado y confirmado. Las fichas aportan evidencia
de la pieza; una edición posterior del producto no reescribe automáticamente
una bicicleta ni una visita. Mantener posiciones y scopes y el contrato de
[workshop](../../BIKE_WORKSHOP_MASTER_SCHEMA.md). PDF/tienda/feeds sólo publican
afirmaciones aceptadas y sus límites, con proyecciones que no filtren evidencia
privada del tenant. **Corrección 2026-10-01:** ningún hecho está confirmado
(`confirmed` es falso en los 4.604 de productos); «aceptada» significa hoy
cualquier origen, también una deducción (§7.5). La tienda lo dice una vez y no
promete verificación (§7.4).

### 7.4 La ficha pública habla con palabras de cliente (2026-10-01, migración 20261002130000)

La tienda lee los mismos hechos que el editor
(`get_public_product_technical_specs`), pero no usaba sus palabras de cliente
porque no existían: mostraba el rótulo del operador («Talón (alambre o
plegable)», «Velocidades declaradas del modelo», «Variante (rango
publicado)»), etiquetas de opción en inglés, el número con punto decimal y la
unidad del motor («34 T»), y lo compensaba con un mapa propio de claves de
2026-05 que ya no calzaba con ninguna ficha; el ETRTO «58-584» salía «58 584».
La ficha estaba detrás de una pestaña que abría en una descripción vacía, en
cajas iguales, encabezada por el SKU.

- **La base es dueña de las palabras de la tienda.**
  `spec_definitions.store_label` nombra el dato para el cliente;
  `spec_template_fields.store_label` lo cambia en una ficha («Velocidades de la
  cadena» en un eslabón rápido, «Para manubrio de» en un tee).
  `spec_definitions.store_hint` explica en una línea un término técnico (TPI,
  ETRTO, OLD, BCD…) y nunca afirma nada del producto. La tienda no tiene
  nombres propios. Ninguna de estas columnas entra al recibo de una lectura del
  nombre.
- **Lo esencial va junto al precio.** `spec_template_fields.store_highlight`
  ordena lo que decide la compra (45 fichas); la tienda muestra hasta cuatro.
  Sin orden toma los primeros de la ficha. Un «No» nunca es esencial, uno solo
  no se destaca, y los extremos de un cassette se leen «11-34 dientes».
- **Los grupos son de tienda:** Medidas, Características (incluye lo declarado
  por el fabricante: «Según el fabricante» era el rol de la ficha, no un título
  de tienda), Qué incluye y Marca y modelo. El SKU queda junto al stock.
- **El número se escribe a la chilena** (57,1 mm; 1.000 lúmenes), la unidad en
  palabras (dientes, unidad/unidades) y una talla comercial en pulgadas
  conserva su punto, como viene impresa: 27.5", 2.3".
- **Los filtros del catálogo** usan el mismo nombre de la definición y el
  nombre visible de cada opción (`get_public_spec_option_labels_v1`). El filtro
  sigue guardando la etiqueta, que es lo que citan los enlaces compartidos
  (`spec.drivetrain_mode=Derailleur` se lee «Con cambio trasero»).
- **El origen se dice una vez:** «Ficha preparada por nuestro equipo con
  información del fabricante y del proveedor.» bajo la ficha, con una forma de
  preguntar (el WhatsApp del sitio) al lado. Un producto sin datos técnicos (un
  café, un recuerdo) no anuncia una ficha que falta: su sección se llama
  «Detalles del producto» y muestra la descripción y la ayuda.

**Regla:** un dato visible al cliente con valor en un producto publicado lleva
`store_label`; el read-back de 130000 lo exige, y una pasada de catálogo que
publique campos nuevos los nombra en la misma migración. Un campo que sólo
trae texto de proveedor o notas de conciliación no es visible al cliente
(`published_variant_label` «12-32T (br)», `rear_derailleur_supplied_adapter_reference`
«Riveted adapter (ROAD type)», `rim_joint_designation` «Sleeve»).

Lo que la tienda todavía no mostraba (2026-10-01, 1.600 publicados): 347 sin
ningún dato público y 810 con uno o dos; la horquilla sin aro fuera de una
tabla oculta (`fork_tire_clearance_configurations`); tablas ocultas al cliente
con datos útiles (presión máxima del neumático, dientes de cada plato).
**Corrección 2026-10-01:** se dijo «el rodado de 252 productos en un campo
retirado»; 237 de esos 252 ya tienen su sucesor proyectado desde el
2026-09-16 (`apply_legacy_projections.py`) y sólo 15 quedan, todos ambiguos
por regla (24 x 1 3/8 puede ser 540 o 520; un 26" sin ancho no se proyecta).
Lo resuelven §7.5 y §7.6.

### 7.5 Las tablas se leen por su vista; lo deducido se muestra (2026-10-01, migración 20261002140000)

Una tabla de la ficha (`rows_schema`) guarda lo que se documenta fila por
fila. La tienda sólo sabía mostrarla entera, con el rótulo de operador de
cada columna, el documento y la URL de la fuente, así que 17 tablas con datos
en productos publicados estaban ocultas.

- **`spec_definitions.store_view`** dice qué lee el cliente de cada fila:
  `format` (plantilla con `{columna}`, o una lista que se prueba en orden),
  `only` (sólo filas con esos valores: «Compatible declarado», «Admitido por
  la fuente», una operación admitida), `sort_by`/`sort_desc`, `join`,
  `suffix`, `distinct` y `replace`. Lo arma
  `spec_rows_store_display_internal_v1`; los números van con coma decimal. Una
  vista que no deja nada saca la fila de la ficha. Sin vista, una tabla
  visible se muestra entera (las cámaras).
- Una vista se juzga entera al guardarla (`spec_definitions_store_view_check`
  con `spec_store_view_problem_internal_v1`, que dice qué tiene mal): sin
  `format` no hay vista, cada `{columna}`, `only` y `sort_by` nombra una
  columna de la tabla, las banderas son sí o no y cada patrón de `replace`
  compila. La tienda lee la vista para cada producto, y una vista que fallara
  al leerse apagaría la ficha entera de todos sus productos, no sólo esa
  tabla (revisión de Codex, 2026-10-01).
- Las 17 vistas: dientes de cada piñón («11-13-15-…-34 dientes»), platos
  («42-34-24 dientes»), presión máxima del neumático y del bombín, aro y
  neumático más ancho de la horquilla, velocidades del cambio trasero, cadena
  compatible, mandos, peso de la cadena, abrazadera y transmisión del
  desviador («3x7 o 3x8»), cadenas de un eslabón rápido, para qué sirve una
  herramienta, componentes de un kit, circuitos de un freno y eje de motor de
  una biela. La tienda escribe el aro de la horquilla como se pide
  (`forkWheelLabel`: «29" / 700c · neumático hasta 2.3" (58 mm)»). El
  neumático más ancho es un máximo de calce: la pulgada nunca promete más que
  los milímetros guardados (el décimo que cabe en ellos, con el medio
  milímetro de redondeo del registro). 60 mm dice 2.3", no 2.4" (61 mm).
- Una columna numérica de esas tablas con el nombre de un campo filtrable
  (el aro de la horquilla, el manubrio de un mando) ya alimenta los filtros
  del catálogo; esas columnas tienen nombre de tienda.
- **Lo deducido se muestra.** Desde `20260915034000` la tienda escondía un
  dato `inferred` mientras nadie lo confirmara, y nadie confirma: 229 datos de
  133 cámaras publicadas (butilo, sin líquido) nunca salían. El origen de un
  dato queda en el editor; no decide si se publica (dueño: «nadie pidió eso de
  que los datos tuvieran que sí o sí ser respaldados con fuente
  documentada»). Vale para la ficha y para los filtros.

### 7.6 El catálogo se completa con criterio de experto (2026-10-01, migración 20261002150000)

**Regla:** un dato de la ficha no necesita documento, URL ni cita. Lo que un
vendedor experto sabe del producto —por su nombre, su descripción, su marca,
su modelo y la línea del fabricante— se escribe; lo que de verdad no se sabe
se deja vacío. No se propone «investigar con documento» como requisito.

- **`record_product_spec_expert_value_v1(producto, campo, valor, tanda,
  razón, modelo)`** escribe en cualquier campo vigente de la ficha (no sólo
  los filtrables), con origen `research` («De la investigación del catálogo»
  en el editor) y un recibo en `spec_fact_expert_fills` (tanda, modelo,
  razón opcional). Sólo llena un campo vacío, reemplaza una deducción que
  nadie confirmó o corrige un dato de una tanda anterior que nadie tocó: lo
  escrito a mano, lo confirmado, el texto del proveedor, una lectura del
  nombre, la ficha anterior y la investigación con evidencia se conservan. Las
  reglas de la ficha siguen siendo el juez (una cámara sólida no puede ser
  tubeless: se rechaza).
- «Nadie lo tocó» se decide por la **huella** del dato
  (`spec_fact_fingerprint_internal_v1`: valor, opciones, origen y
  confirmación) guardada en el recibo, no por la hora: dentro de una
  transacción `now()` no cambia y una corrección pasaba por intacta (revisión
  de Codex, 2026-10-01).
- **`discard_product_spec_expert_batch_v1(tanda)`** deshace una tanda entera,
  producto por producto bajo el candado del editor de la ficha, salvo los
  datos cuya huella ya no es la del recibo.
- **Las tablas tampoco exigen fuente:** 88 de 150 pedían en cada fila el
  documento, la URL o el «alcance» de la fuente. Esas columnas son opcionales
  y el disparador `spec_rows_source_optional_guard` (23514) impide volver a
  exigirlas. Una fila de horquilla puede llevar sólo su aro: el neumático más
  ancho deja de ser obligatorio.
- El llenado corre como el actor real con
  `scripts/inventory/fill_expert_values.py` (`--mode dry` con rollback,
  `--prelude` para ensayar contra una migración que producción todavía no
  tiene; sale con error si un tramo falla, porque en `commit` los tramos
  anteriores quedan escritos). La primera tanda, `catalogo-experto-2026-10-01`, son 2.938 valores en
  1.175 productos de 59 familias, ensayados en producción sin un rechazo
  (`docs/development/product-specs-research-2026-09-05/expert-fill-2026-10-01/`);
  con ella los productos con tres datos o más pasan de 504 a 1.151 y los que
  no tienen ninguno de 281 a 79. Las opciones de un campo se acotan por ficha
  (`form_contract.allowed_options`) y cada tabla tiene su propia versión de
  esquema: un compilador que use las de la definición o asuma la versión 1
  escribe valores que la base rechaza.

## 8. Resultado de compatibilidad

| Resultado | Requisito |
|---|---|
| Compatible confirmado | Todas las interfaces críticas de esa consulta tienen soporte vigente y no hay conflicto |
| Compatible con condiciones | Existe una receta soportada, con requisitos adicionales explícitos aún por resolver o instalar |
| Incompatible | Hay una contradicción aplicable demostrada para ese montaje; indicar alcance directo/adaptado |
| Sin confirmar | Falta dato, cobertura o evidencia, sin contradicción demostrada |
| En conflicto | Hechos o fuentes aplicables se contradicen; necesita resolución |

Una consulta puede confirmar una **interfaz** y seguir sin confirmar el montaje
entero. No mostrar el primer resultado como aprobación global. Ausencia de regla
positiva no implica incompatibilidad; ausencia de regla negativa no la aprueba.

## 9. Migración por entregas verificables

1. **Inventario semántico**: mapear las hojas reales, sus campos y escritores;
   clasificar aliases, datos ambiguos y claims sin evidencia. Este documento y
   la matriz son el punto de partida, no un backfill autorizado.
2. **Núcleo común**: estados, IDs, versión de reglas, evaluador, errores y
   comando atómico. Cadenas y conectores como primera implementación completa,
   incluyendo KMC multicompatible y LINKGLIDE como controles positivos.
3. **Transmisión restante y pedalier**: integrar las reglas actuales útiles y
   retirar las bandas de ancho/perfiles universales sin soporte; no romper
   reglas de pedalier válidas al centralizarlas.
4. **Frenos y ruedas**: interfaces de seguridad, SHIS/rodamientos, cámaras y
   consumibles; completar plantillas superficiales y categorías sin mapeo.
5. **Contacto, suspensión, e-bike y resto del catálogo**: activar familias
   según cobertura de fuentes, manteniendo explícitos los huecos de evidencia.
6. **Datos legados**: previsualización con conteos, causas y procedencias;
   revisión y migración por ámbito. No limpiar ni «corregir» productos por
   nombre, marca o heurística. Los snapshots históricos permanecen auditables.

Una regla nueva entra primero en evaluación comparativa sin alterar los hechos;
se revisan falsos positivos/negativos antes de activarla. No hacer un periodo
de «sólo advertencias» equivalente a publicar compatibilidades no validadas.
Rollback de versión conserva datos, referencias y eventos; nunca restaura en
silencio afirmaciones que ya se sabe contradictorias.

## 10. Aceptación de una futura implementación

Las fixtures se derivan de las fuentes y casos reales, no de copiar el código.
Esta ronda sólo ejecutó una sonda local y lecturas; esta lista aún no está probada.

- X8 identificada: 6/7/8 y compatibilidad cruzada permitidas según fuente;
  11/128 contradice la referencia. Marca KMC no obliga a ecosistema KMC.
- X11 identificada no se transforma en universal 9/10/11 por su ancho.
- eGlide 9/10/11 LINKGLIDE es válida; esas velocidades no autorizan otros sistemas.
- Road Flattop, Eagle y T-Type preservan prohibiciones y excepciones documentadas.
- Cambiar modelo/prerrequisito invalida sólo derivados y conserva conflictos
  manuales. Revertir un cambio recupera el borrador sin valores fantasma.
- Reordenar las selecciones produce el mismo resultado final. Conjunto vacío,
  desconocido, no aplica, falso y operador inválido se distinguen.
- XD→XDR condicionado no habilita XDR→XD; dos interfaces compatibles no certifican
  una receta completa. Un adaptador existente no prueba que esté instalado.
- Casos positivos, negativos y desconocidos de **cada fila de la matriz**:
  incluyen ISO/BSD, tiro, SHIS, pedalier de dos interfaces y suspensión.
- Cliente/API/OCR/importación producen el mismo rechazo sobre el mismo estado.
  Escritura parcial, concurrencia, reintento y plantilla obsoleta son verificables.
- Cambio de etiqueta o idioma no rompe IDs; error de carga no borra hechos;
  producto guardado y ficha fallida nunca aparecen como éxito completo.
- RLS/tenant, espejos, proyección pública y lectores legados conservan contratos.
- Pruebas de dominio y servidor, read-back productivo al desplegar, y frames
  reales en hosts registrados, desktop/tablet/teléfono, claro/oscuro, antes de
  llamar a la implementación terminada.


### Frontera de datos retirados (2026-09-06, implementación local)

Un rol `legacy` pertenece al uso del campo en una plantilla, no al nombre global de la definición. Su valor permanece auditable con ID, fuente, confirmación, opciones, lecturas y timestamps; omitirlo al guardar o reenviarlo sin cambios no lo borra ni lo reatribuye. La validación sólo recibe hechos activos de la plantilla, también al evaluar prerequisitos y pares de medidas. Los lectores de búsqueda, compras, taller y tienda usan esa misma frontera. La escritura ordinaria rechaza cambiar un hecho retirado; una corrección histórica necesita un comando de reparación explícito y trazable.

Un kit de fabricante puede tener varios miembros técnicos sin ser un set comercial de inventario. Cada miembro necesita identidad/función/interfaz propia. Los flags comerciales, stock e hijos existentes no se modifican para describir esa composición técnica.


### Condiciones tipadas y transporte exacto (2026-09-06, borrador 180000)

Las relaciones v2 declaran `value_type` en cada condición: `decimal`, `token` o `boolean`. Los decimales viajan como cadenas desde PostgreSQL; el cliente compara su representación decimal exacta, sin `double` ni conversión a entero de ancho fijo. Un JSON number recibido como observación v2 queda desconocido, porque un cliente web podría haberlo redondeado antes de evaluar. La proyección productiva de configuraciones a este formato sigue siendo un gate: los contextos antiguos no satisfacen automáticamente ese contrato.

`eq`/`in` respetan el tipo declarado: el token de modelo `01` no equivale a `1`; los decimales `28.60` y `28.6` sí representan la misma magnitud; `false` booleano no equivale al texto `false`. `lt/lte/gt/gte` requieren magnitudes. Una fila junta requisitos; las alternativas preservan sus parejas de medidas y fuentes. Fuera de las filas declaradas no significa incompatibilidad física.

Cliente y servidor validan la misma gramática de URL de fuente: HTTP(S), host DNS, puerto numérico válido, ruta codificada; no credenciales, IP literal ni escapes incompletos. No se sustituye una URL malformada por una fuente supuesta. Las fixtures compartidas incluyen puertos inválidos y medidas que antes se confundían por redondeo. La igualdad estructural del motor no reemplaza la revisión de la afirmación OEM.

### Identidad de definición antes de etiqueta (2026-09-06)

Un tenant puede definir una clave igual a una definición global. El ID que pertenece a la plantilla efectiva se resuelve antes de producir la bolsa de etiquetas o evaluar criterios. Un hecho con la misma clave pero otro ID permanece fuera de la ficha, con su valor propio y procedencia en datos conservados. No puede satisfacer búsquedas, sobrescribir la observación vigente ni cambiar el resultado de una comparación de guardado sin cambios.

El lector automático de compras usa esa misma resolución, rechaza campos legacy/no asignados y valida las dependencias antes de devolver éxito. La proyección histórica verifica tipo y alcance del sujeto también en DELETE: borrar una observación de bicicleta no puede borrar la proyección de un producto aunque sus UUID coincidan.


### Observaciones que conservan su configuración (190000, 2026-09-06)

Los campos `json` con `validation_rules.rows_schema` usan `spec_facts.value_json`.
Cada fila conserva un ID, sus celdas tipadas y sus fuentes. Nunca se proyectan
listas de diámetros y anchos independientes: la pareja pertenece a la misma
fila. El esquema cierra claves/tipos, conserva decimales como texto exacto,
distingue booleano falso de ausente, comprueba la unicidad declarada cuando
corresponde al objeto y valida
mínimo/máximo dentro de la fila. Falta de dato es observación incompleta.

Las referencias y hechos fijan el significado del esquema: editarlo o borrarlo
requiere una migración explícita. Un guard toma `FOR SHARE` de la definición al
escribir una fila o referencia; la edición de metadata toma la fila de definición.
El escritor antiguo rechaza la ficha estructurada incluso si omite su campo.
La historia conserva definición y esquema; los consumidores públicos muestran
etiquetas/unidades. `get_product_spec_typed_configurations_v1` lleva revisión,
plantilla efectiva, IDs de definición, tipo explícito y números leídos como
`numeric::text`, sin inferir identidad ni elegir un miembro de un conjunto.
La adopción por los evaluadores de ensamblajes es una fase posterior; este
transporte por sí solo no aprueba un montaje ni llena productos.

**Extensión del motor publicada 2026-09-08:** `rows_schema.version: 2`
admite `strict_ordered_pairs` para dos columnas numéricas de la misma unidad
cuando el dueño del dato exige primera < segunda. `ordered_pairs` conserva
su significado inclusivo. Declarar ID/OD de un cuerpo anular en una fila no
hereda las restricciones escalares: el esquema de ese cuerpo debe expresar
su par. Igual unidad no demuestra igual dueño físico ni mismo datum; esa
declaración se revisa en la familia. Ausencia no se convierte en contradicción,
ni se comparan celdas de filas distintas. La versión de cada sobre debe
coincidir con el esquema; v1 no acepta la clave nueva. Los esquemas publicados
con observaciones/referencias conservan la guarda de significado, y adoptar v2
exige migración explícita y cliente compatible. La migración `20260908185800`
publicó y verificó el motor sin activar esquemas v2 ni cambiar productos;
la adopción de metadata y la distribución del cliente siguen pendientes. Ver
[evidencia y pendientes](../development/product-specs-research-2026-09-05/strict-row-order-readiness-2026-09-08.md).


### Requisitos de ficha por campo (2026-09-06, migración 20260906200000)

El contrato opt-in `rules_version:2` distingue aplicabilidad (`allowed_when`),
completitud (`required_when`), prerrequisitos y subconjuntos de opciones. La AST
cerrada admite constantes y alternativas de predicados tipados; no expresa
compatibilidad de un ensamblaje. Las guardas diferidas validan el contrato final
tras insertar sus campos y serializan cambios concurrentes de metadatos. Su grafo
incluye la visibilidad heredada, que se conjuga con la nueva en UI y SQL.
Una dependencia retirada/ajena, un ciclo o un token fuera del dominio invalida
la definición de la ficha. Una respuesta faltante produce pendiente; una
respuesta contraria a su aplicabilidad se conserva visible y bloquea guardar.
Cambiar una clave o unidad incrementa la revisión de sus plantillas.

La compilación global es propuesta mientras sus gates sean falsos. Ni el
flag `verified` del borrador de Claude ni un fixture sintético certifican una
regla mecánica. El [checkpoint global](../development/product-specs-research-2026-09-05/global-audit-and-sanitation-2026-09-06.md)
separa código aplicado, metadatos compilados, evidencia y productos aún sin llenar.

### Transporte exacto del editor (2026-09-07, migración 20260907010000)

El editor y su lector de plantillas por categoría usan
`get_product_spec_editor_context_v2`: observaciones, definición, opciones,
límites y versión salen de una única instantánea SQL. Los números escalares,
valores iniciales y límites viajan como texto decimal desde PostgreSQL; volver
a convertir un `double` a texto no recupera sus dígitos. Los identificadores,
versiones, booleanos, tokens y sobres de filas conservan sus tipos propios.
`get_product_spec_references_v2` aplica lo mismo a los hechos OEM.

El campo de entrada conserva texto, incluida la coma decimal, el signo y un
exponente incompleto mientras se escribe; sólo el validador exacto decide si
es guardable. El escritor agregado usa la cadena canónica y compara min/max,
positividad e integridad sin conversión binaria. Un número de máquina heredado
fuera de la magnitud segura se rechaza; el usuario debe recargar su fuente,
no se inventan los dígitos perdidos. El parser comprueba el exponente mínimo
antes de restar escala para evitar desbordamiento nativo.

Las funciones v1 mantienen su formato y hash; este cambio no altera los hechos
del catálogo, bicicletas o trabajos ni su procedencia. Las lecturas de otros
consumidores y los criterios propios de compras no quedan declarados exactos
por este cambio: requieren su adopción del transporte tipado y prueba efectiva.


### Coherencia entre configuraciones (2026-09-07, 0200 aplicado/verificado)

La plantilla puede declarar `row_coherence: {version: 1, links: [{id, field,
column, target_field, label_columns}]}` y `scalar_ordered_pairs: [[min, max]]`
con `rules_version: 2`. El enlace almacena `row.id`, nunca una etiqueta; no
infiere identidad por `unique_by`. El selector presenta rótulos derivados y
conserva valores huérfanos hasta su corrección. Unknown completo es pendiente;
ID ajeno conocido y formato inválido bloquean. La integridad alcanza la RPC y
los constraints diferidos existentes, y las parejas comparan números exactos
en la misma unidad. Ambos extremos de un rango contradictorio se omiten del
sitio público. No es una regla de ajuste mecánico ni de suma de potencias.

Insertar o modificar relaciones sobre definiciones con hechos/referencias
requiere migración de datos revisada; cambiar sólo rótulos no reasigna filas.
Los lectores tipados conservan IDs y ofrecen `row_labels` aparte. Todo aplicador
debe preservar IDs de filas no reemplazadas y el historial de evidencia.
Ver [implementación, diferencias y límites](../development/product-specs-research-2026-09-05/row-coherence-integration-2026-09-07.md).

### Citas numéricas del lector (2026-09-07, 2100)

El lector preserva ceros enteros, signos y precisión exacta al contrastar un
número con su cita; null/NaN/infinito se rechazan. Una cifra no demuestra por
sí sola el campo, unidad o identidad del producto. El lector mantiene su
procedencia `name_reading` sin convertirla en aprobación OEM. No hace conversión
de unidades ni aritmética sobre la cita. Verificador productivo:
`product-spec-number-quotes-verify.sql`, en la carpeta de investigación.

### Requisitos dentro de una configuración (2026-09-07, 2200 aplicado/verificado)

`form_contract.row_conditions` versión 1 declara por campo de filas los mapas
`allowed_when`, `required_when` y `allowed_options` de sus columnas. Requiere
`rules_version: 2`; cada predicado consume exclusivamente celdas de esa misma
fila con tipos y números exactos. No toma requisitos de otra fila ni del nivel
escalar. Se validan dominios, columnas, opciones y ciclos al publicar. Un
`required` estático del esquema no puede debilitarse mediante una condición.

Una respuesta desconocida deja un pendiente; una respuesta conocida que vuelve
inaplicable un dato conservado produce `row_field_applicability` bloqueante.
El editor sincroniza el retiro explícito de ese dato y restringe también los
selectores de tokens abiertos y referencias. Una fila parcial se conserva con
sus IDs y fuentes. Estas reglas no son una aprobación mecánica OEM.

La versión de plantilla se lee bajo SHARE antes de guardar el agregado. Al
publicar coherencia, las definiciones afectadas se bloquean en orden estable
contra los escritores de hechos/referencias y la población se consulta después
de esperar. La prueba en ambos órdenes reproduce y corrige la carrera del alta
y de referencias; un deadlock revierte la transacción y exige releer antes de
reintentar. No se relajan procedencias ni permisos de `bike`/`job_bike`.
Evidencia: [condiciones y concurrencia](../development/product-specs-research-2026-09-05/row-condition-integration-2026-09-07.md).

### Investigación autenticada y simulación (2026-09-07, 2300 aplicado/verificado)

`get_product_spec_research_snapshot_v1` lee en una instantánea la identidad
guardada, el editor exacto, todas las observaciones (también huérfanas y con
alcance), opciones y recibos. Sus huellas detectan cambios del producto,
contrato, referencias y evidencia. Una huella no autoriza una escritura.
Los lectores de referencias v1/v2 validan el ámbito global de definición y
opción antes de proyectar sus etiquetas; v1 conserva su transporte anterior.

`preview_product_spec_research_v1` exige esa preimagen actual, aplica un delta
de identidad limitado y simula hechos activos. Una tabla se actualiza por ID
de fila conservando las celdas, filas y fuentes omitidas; se valida el resultado
completo. La referencia debe pertenecer a la familia y sus IDs a la plantilla.
Nunca retorna autorización de aplicación ni aprobación mecánica.

El contrato de propuesta v2 archiva procedencia por campo y requiere revisión
independiente del contenido exacto. El escritor agregado existente no acepta
un delta de investigación como si fuera una ficha completa, pues omitiría
observaciones. El futuro aplicador de sólo ficha debe preservar todo lo ajeno
al delta, bloquear deriva, verificar el backup y producir recibo. El saneamiento
global continúa siendo una condición previa al llenado.

El [candidato local de aplicación](../development/product-specs-research-2026-09-05/research-application-readiness-2026-09-07.md)
ya implementa ese límite, sin activación productiva: paquete ligado a proyecto,
tenant, actor, revisión independiente y preimagen íntegra; registro privilegiado
del comando exacto; escritura de hechos cambiados con procedencia `research`
separada de una observación `mechanic`; y recibo atómico de antes/después.
Una observación físicamente confirmada requiere adjudicación explícita antes de
reemplazarla. Las columnas comerciales y observaciones ajenas al delta se
comparan completas, sin lista reducida de precio/costo como sustituto.

Una respuesta perdida no autoriza crear otra operación. El cliente consulta el
registro y recupera su recibo; si ya se aplicó, no vuelve a simular la propuesta
obsoleta ni repite la escritura. Una edición posterior se informa y conserva.
El ensayo local recorrió SQL/Python y tres contenciones entre dos conexiones,
pero faltan revisión final, despliegue, lectura autenticada publicada y cierre
global antes de operar. Las huellas son trazabilidad, no certificación mecánica
ni prueba de que un investigador leyó una fuente.

### Valores condicionados y alcance de contenido (2026-09-07)

La infraestructura 2400, aplicada/verificada, amplía `row_conditions` con
`value_when`: antecedentes tipados pueden exigir un valor concreto en la misma
fila. Una contradicción explícita bloquea; ausencia o antecedente desconocido
dejan pendiente. «Kit opcional» no implica accesorio ausente. No se agregan
observaciones automáticamente ni se infiere un SKU desde la aplicación.

El contenido de un producto y su configuración de montaje tienen dueños
distintos. `included_chainring_count` cuenta coronas dentadas suministradas:
un monobloque con dos coronas cuenta dos, aunque sea una unidad comercial.
Las filas de contenido no exigen posiciones de montaje distintas; repuestos
suministrados pueden compartir posición. Opciones no compradas, condiciones
de pesaje y lecturas duplicadas no crean piezas incluidas. La cantidad legacy
no se transforma automáticamente en este conteo.

El motor 2500, aplicado/verificado en producción el 2026-09-07, implementa `row_coherence.version: 2` con
`cardinalities: [{id, field, total_field}]`, además de sus `links` existentes.
Los clientes anteriores rechazan esa versión; no pueden ignorar el conteo.
Cada extremo pertenece a la plantilla activa, el total tiene dominio entero
no negativo y la relación participa del grafo de requisitos. Para filas
válidas con IDs distintos, más filas que el total es conflicto y menos filas
es información incompleta. Un total ausente no se deduce de las filas; una
tabla malformada no se cuenta descartando sus elementos inválidos. Dientes
desconocidos no borran una corona documentada. Igualar el conteo no aprueba un
montaje ni concilia automáticamente `kit_members.quantity` con coronas.

La activación local inicial es sólo para contenido de `crankset`, mediante
`compile_product_spec_cardinality_addendum.py`. La capacidad genérica y la
activación de metadatos son entregas distintas; los resultados y el estado
productivo de 2500 se registran en el
[checkpoint de integración](../development/product-specs-research-2026-09-05/cardinality-integration-2026-09-07.md).
Los conjuntos de
transmisión que no tienen tabla de coronas no reciben esa dependencia.

**Extensión candidata 2026-09-08, todavía local:** `row_coherence.version: 3`
permite alternativamente `{id, field, group_by, total_column}`. `group_by`
identifica un link existente de esa misma tabla; el total es una columna entera
con mínimo no negativo de su destino. Cada fila padre se cuenta por separado,
sin compensar faltantes con sobrantes de otro grupo. La incidencia señala el
campo, ID y columna de total del padre; `collection_field` conserva el dueño
de aplicabilidad de las filas contadas. Faltantes y dueño desconocido permanecen
pendientes; un dueño inexistente explícito es conflicto. Una fila malformada
no se elimina del conteo para producir una apariencia de consistencia.

V1 y V2 siguen cerradas a esta sintaxis, y V3 también admite la forma escalar
anterior. El candidato no activa ninguna plantilla. Contar por configuración
no aprueba compatibilidad ni convierte el catálogo de variantes del fabricante
en contenido del SKU. Véanse [evidencia y límites de integración](../development/product-specs-research-2026-09-05/grouped-cardinality-engine-candidate-2026-09-08.md).

Una declaración de presión también conserva su alcance documental: cifras
impresas en unidades distintas no se convierten ni se funden, y un máximo
hookless no se promociona a todos los montajes. Repetir un perfil y método en
otra declaración no demuestra por sí solo duplicidad o incompatibilidad. Las
fuentes discrepantes permanecen sin aprobación automática hasta resolver su
alcance, identidad y revisión.

Una fuente que no declara aprobación de un uso no demuestra que ese uso esté
prohibido. Los campos de exclusión (`not_for` u otros) requieren una exclusión
respaldada; la carencia de evidencia queda pendiente. Un proveedor presente
en el título no se convierte en fabricante ni prueba que un registro suelto
sea una contraparte administrativa. Los servicios con materiales y los kits
conservan su unidad comercial durante el saneamiento, con atributos del
material y ejecución del trabajo en sus respectivos dueños. Inactivo cambia
la prioridad operativa, no la pertenencia al alcance de revisión del catálogo.

<!-- Vino del Master Schema el 2026-12-22. -->

## Ficha de pedalier: cascada guiada y registro unificado (2026-08-21)

Esta sección reemplaza la idea de que la ficha técnica es una lista plana de
campos independientes. Un pedalier no se describe con campos sueltos: la caja
del cuadro decide qué preguntas existen, y algunas respuestas **agregan**
campos en vez de sólo esconderlos.

### Dos mecanismos distintos, no uno

- `spec_template_fields.visibility_rules` decide **si el campo existe**.
- `spec_template_fields.option_rules` decide **qué opciones quedan** dentro de
  un campo que sí existe. Es columna nueva; antes esto no se podía expresar y
  por eso se podía elegir «Rodamiento sellado» en una caja *a presión*, que es
  imposible.

El evaluador de Dart (`SpecEngineService.allowedOptionsFor`) intersecta las
reglas que calzan y entiende `is_set` / `not_set`, para poder preguntar por el
orden de la cascada y no sólo por valores.

### La cascada empieza por la caja, no por el producto

`bb_shell_standard` («Caja de motor») es la primera pregunta y gobierna a las
demás. Elegir `BSA / Caja inglesa 34,8 mm (1.37") x 24` con construcción
`Cubetas y canastillo` lleva la ficha de 3 a 8 campos: aparecen mano de la
rosca, diámetro exterior de cubeta, tamaño y cantidad de bolitas. Elegir
`A presión` elimina la rosca por completo.

Las combinaciones están simuladas: 15 cajas × las construcciones que cada una
admite, 70 combinaciones verificadas en `test/unit/spec_cascade_bottom_bracket_test.dart`.

### Un campo se esconde sólo cuando se sabe que no aplica

`spindle_length_mm` **no** se esconde mientras la interfaz del eje esté sin
responder. La razón es concreta: `saveProductSpecValues` borra las
definiciones de la plantilla que no vienen en el payload, así que esconder un
campo por «todavía no sé» habría borrado 118 mm de 29 productos en el primer
guardado. La regla usa una lista `not_in` de paso: se esconde ante una
interfaz que lo hace inaplicable, nunca ante el desconocimiento.

### El vocabulario es chileno y sale del catálogo real

`Rodamiento sellado`, `Cubetas y canastillo`, `Integrado`, `A presión`,
`Caja de motor`. Las medidas van en milímetros con la pulgada entre
paréntesis y sólo en la caja: `BSA / Caja inglesa 34,8 mm (1.37") x 24`.

Los valores acotados de las medidas se derivaron del catálogo, no de memoria:
una lista escrita a mano rechazaba 12 de 34 pedaliers reales (110,5 · 113,5 ·
118,5 · 124 · 124,5 · 125 · 125,5 · 127). Misma causa detrás del defecto ya
corregido de `valve_length_mm`, que no admitía 40 ni 48 —las dos longitudes
Presta más comunes del catálogo— y por eso el asistente no las podía buscar.

### La migración terminada (2026-08-21)

**Los seis lectores y la escritura leen y escriben el registro.**

| capa | estado | cómo se comprobó |
|---|---|---|
| `get_public_product_technical_specs` (tienda) | movido | 5 filas correctas + la página real |
| `assistant_inspect_inventory_schema_v3` | movido | cobertura y vocabulario del registro |
| `assistant_inventory_technical_predicate_source_internal_v1` | movido | calza por construcción y largo, rechaza lo que no |
| `SpecEngineService.getProductSpecValues` | movido | forma de la consulta contra producción |
| `BikeProductCompatibilityService` | movido | 49/49 tests |
| `BulkProductEditService` | movido | analizador limpio |
| `service_profile_questions_resolved_v1` (wizard) | movido | opciones del registro, preguntas de visita intactas |
| **escritura** | movida | `save_product_spec_facts_v1`, transacción única |

**El espejo se dio vuelta.** La app escribe `spec_facts` y un trigger mantiene
`product_spec_values` al día como copia. No hay trigger en las dos direcciones,
así que no hay ciclo posible; el read-back lo afirma.

**`display_value` desapareció del camino de escritura.** Era una copia
congelada de la etiqueta y era justo lo que obligaba a reescribir productos al
renombrar un valor.

### La prueba, hecha en producción

Un `UPDATE 1` sobre `spec_definition_values.label` cambió al instante lo que
muestran **la tienda, la ficha del producto y el vocabulario que ve el
asistente**, sin tocar un producto, una regla ni una migración. Esa misma
operación esa mañana costó cuatro lugares y se escapó uno.

Y escribir un hecho en el registro actualizó la copia sola, verificado con un
antes y un después.

### Lo que queda, y por qué no se hizo hoy

- **Los siete canonizadores de Dart** siguen en pie porque el lado de la bici y
  el wizard aún guardan su vocabulario en blobs y `options_json`. Borrarlos
  exige migrar la escritura de esas dos capas, que es otra fase.
- **`product_spec_values` y los blobs siguen existiendo** como copia. Retirarlos
  es seguro sólo cuando nada los lea; hoy ya nada de la app lo hace, pero
  conviene dejar la copia viva un tiempo antes de borrar la tabla.
