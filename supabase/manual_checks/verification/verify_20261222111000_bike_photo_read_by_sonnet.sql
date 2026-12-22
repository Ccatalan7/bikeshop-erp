-- Sólo lectura, después de 20261222111000.
select 1 / (case when (select count(*) from public.claude_model_routes r
    where r.route = 'bike_photo_read' and r.line = 'sonnet' and r.model like 'claude-sonnet-%') = 1
  then 1 else 0 end) as la_lee_sonnet;
select 1 / (case when (select string_agg(c.kind || ' ' || c.to_model, ', ') from public.claude_model_changes c
    where c.route = 'bike_photo_read') = 'start claude-sonnet-5-6'
  then 1 else 0 end) as sin_avisos_de_la_comparacion;
