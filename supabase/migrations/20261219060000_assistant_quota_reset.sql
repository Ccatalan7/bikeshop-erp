-- La pregunta rechazada no queda en el historial. El momento para repetirla
-- es el fin del bloque que comprobó la base, incluso si la espera por el
-- candado cruzó al bloque siguiente. El límite de simultáneas, en cambio,
-- se libera al terminar una respuesta y no tiene una hora de reinicio.
-- Prueba: supabase/tests/assistant_quota_reset.sql
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261219060000_assistant_quota_reset.sql
begin;
set local lock_timeout = '5s';

-- Conserva los permisos, el SQLSTATE y los mensajes de la RPC vigente.
do $sync$
declare
  definition text := pg_get_functiondef(
    'public.assistant_begin_run_v1(uuid,text,text,text,uuid,integer,integer,integer,text,integer)'::regprocedure);
  bucket text := $sql$date_bin('5 minutes', statement_timestamp(),
      '2000-01-01 00:00:00+00'::timestamptz)$sql$;
  kind text;
  previous text;
  updated text;
begin
  if cardinality(string_to_array(definition, '''five_minutes'', ' || bucket)) <> 3 then
    raise exception 'Cambió la ventana de las preguntas al asistente';
  end if;
  foreach kind in array array['request', 'tenant'] loop
    previous := format('raise exception ''Assistant %s quota exceeded'' using errcode = ''P0001''', kind);
    updated := previous || format($sql$,
      detail = 'retry_at=' || extract(epoch from %s + interval '5 minutes')::bigint$sql$, bucket);
    if cardinality(string_to_array(definition, previous || ';')) = 2 then
      definition := replace(definition, previous || ';', updated || ';');
    elsif cardinality(string_to_array(definition, updated || ';')) <> 2 then
      raise exception 'Cambió la admisión del asistente (%)', kind;
    end if;
  end loop;
  execute definition;
end
$sync$;

commit;
