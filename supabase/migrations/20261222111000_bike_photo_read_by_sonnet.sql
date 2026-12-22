-- Las fotos de una bici las lee Sonnet 5.6. Se midió el 2026-12-22 con una bici
-- conocida, tres lecturas completas de cada uno:
--   Sonnet 5.6 · 3 de 3 fichas correctas · 7 a 12 s ver, 13 a 14 s buscar · US$0,12 por bici
--   Opus 5.6   · 2 de 3 (una vez la versión Expert) · 9 s ver, 17 a 24 s buscar · US$0,31
--   Haiku 5.5  · sólo ver · 6 s y casi gratis, pero inventa piezas y materiales
-- Queda como su punto de partida: los cambios de esa noche eran la comparación, y
-- el dueño los vería en «Hoy» como si le hubieran cambiado el modelo.
begin;
set local lock_timeout = '5s';

update public.claude_model_routes
   set line = 'sonnet', model = 'claude-sonnet-5-6', previous_model = null, changed_at = clock_timestamp()
 where route = 'bike_photo_read';
delete from public.claude_model_changes where route = 'bike_photo_read' and kind = 'by_hand';
update public.claude_model_changes
   set to_model = 'claude-sonnet-5-6', reason = 'función nueva: acertó más que Opus y cuesta menos de la mitad'
 where route = 'bike_photo_read' and kind = 'start';

commit;
