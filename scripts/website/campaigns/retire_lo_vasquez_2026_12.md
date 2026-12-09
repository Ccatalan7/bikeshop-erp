# Retiro de «En bici a Lo Vásquez» (2026-12-09)

La noche del 7 al 8 de diciembre pasó y vinabike.cl seguía anunciándola el
9 en la mañana: la primera diapositiva del inicio, la de los packs en la guía
y la página de los packs. El editor no tiene «mostrar hasta» (R-42 en
`docs/development/AGENT_ROOT_FIX_PLAN.md`), así que el retiro se hizo con
`apply_retire_lo_vasquez_2026_12.sh`, que escribe los mismos datos que el
editor: una persona los reabre y los cambia sin agentes.

## Qué cambió

| Lugar | Antes | Después |
|---|---|---|
| Inicio, carrusel | 7 diapositivas, Lo Vásquez primera | 6, sin Lo Vásquez |
| Guía `/guias/en-bici-a-lo-vasquez`, carrusel | los packs primero | «La ruta desde Viña del Mar» y «Qué llevar para ir de noche» |
| Guía, sección «En el taller» | enlace a los packs | como antes de los packs, sin enlace |
| `/pagina/packs-lo-vasquez` | publicada | oculta (`is_published = false`) |
| Packs M017, M018 y M019 | en la tienda | fuera del sitio; siguen en el ERP |

La guía sigue publicada: la ruta sirve todo el año y vuelve a ser la
campaña en noviembre de 2027.

## Cómo corre

- `validate` lee los cinco lugares y dice si están como antes, retirados o
  distintos de los dos.
- `apply` y `rollback` escriben en una sola transacción, con los candados
  del editor (`website_page_blocks:<taller>:<página>`). Antes de escribir
  comparan cada bloque con su `md5(block_data::text)` revisado: si alguien
  lo editó, no se escribe nada.
- `retire_lo_vasquez_2026_12.before.json` y `.after.json` son los dos
  estados revisados.

Aplicado el 2026-12-09 y releído en la tienda ese día: el inicio abre con
la diapositiva siguiente y `/pagina/packs-lo-vasquez` ya no está.
