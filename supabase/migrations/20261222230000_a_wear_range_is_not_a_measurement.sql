-- El desgaste de la cadena se puede decir por rangos (2026-12-22). «Configurar»
-- pregunta «entre 0,5 y 0,75» y la hoja guardaba 60 %, como si alguien lo hubiera
-- medido. Ahora guarda el rango en `chain_wear_band`, que hasta aquí sólo sabía decir
-- «menos de 0,50». Lo que la hoja pide lo lee igual que una medición.
--
-- Ver supabase/tests/a_wear_range_is_not_a_measurement.sql.
begin;
set local lock_timeout = '5s';

do $ranges$
declare
  asks constant text := pg_get_functiondef('public.job_sheet_asks_internal(jsonb,boolean)'::regprocedure);
  reason constant text := pg_get_functiondef('public.job_sheet_piece_reason_internal(text,jsonb)'::regprocedure);
  ask_old constant text := $a$when 'chain_wear_band' then case when p_sheet->p.seat->>key.name = 'below_50' then 'ok' else '' end$a$;
  ask_new constant text := $a$when 'chain_wear_band' then case p_sheet->p.seat->>key.name when 'below_50' then 'ok' when '50_to_75' then 'worn' when 'over_75' then 'replace' else '' end$a$;
  reason_old constant text := $r$when 'chain' then case when seen.chain >= 75 then 'Muy gastada' when seen.chain >= 50 then 'Gastada' end$r$;
  reason_new constant text := $r$when 'chain' then case when seen.chain >= 75 then 'Muy gastada' when seen.chain >= 50 then 'Gastada' when seen.chain is not null then null
      when p_seen->>'chain_wear_band' = 'over_75' then 'Muy gastada' when p_seen->>'chain_wear_band' = '50_to_75' then 'Gastada' end$r$;
begin
  if cardinality(string_to_array(asks, ask_old)) is distinct from 2
     or cardinality(string_to_array(reason, reason_old)) is distinct from 2 then
    raise exception 'Revisar cómo la hoja lee el desgaste de la cadena';
  end if;
  execute replace(asks, ask_old, ask_new);
  execute replace(reason, reason_old, reason_new);
end
$ranges$;

commit;
