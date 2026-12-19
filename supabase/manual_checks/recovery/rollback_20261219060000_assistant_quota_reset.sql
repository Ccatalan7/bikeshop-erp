-- Quita sólo la hora de reinicio, sin tocar los límites ni los registros.
begin;
set local lock_timeout = '5s';

do $sync$
declare
  definition text := pg_get_functiondef(
    'public.assistant_begin_run_v1(uuid,text,text,text,uuid,integer,integer,integer,text,integer)'::regprocedure);
  suffix text := $sql$,
      detail = 'retry_at=' || extract(epoch from date_bin('5 minutes', statement_timestamp(),
      '2000-01-01 00:00:00+00'::timestamptz) + interval '5 minutes')::bigint$sql$;
begin
  if cardinality(string_to_array(definition, suffix)) = 3 then
    execute replace(definition, suffix, '');
  elsif strpos(definition, 'retry_at=') > 0 then
    raise exception 'Cambió la admisión del asistente';
  end if;
end
$sync$;

commit;
