-- Vuelve a diez. Si ya se hicieron diez o más preguntas en este bloque,
-- se podrá seguir en el próximo. No se borran solicitudes ni contadores.
begin;
set local lock_timeout = '5s';

-- Reconoce el bloque personal completo hasta la devolución del contador.
-- La hora de reinicio la incorporó 20261219060000. No se recrean los permisos.
do $quota$
declare
  definition text := pg_get_functiondef(
    'public.assistant_begin_run_v1(uuid,text,text,text,uuid,integer,integer,integer,text,integer)'::regprocedure);
  before_change text := $sql$where public.assistant_quota_buckets.request_count < 20
  returning true into v_admitted;
  if coalesce(v_admitted, false) is not true then
    raise exception 'Assistant request quota exceeded' using errcode = 'P0001',
      detail = 'retry_at='$sql$;
  after_change text := replace(before_change, 'request_count < 20', 'request_count < 10');
begin
  if cardinality(string_to_array(definition, before_change)) = 2
     and strpos(definition, after_change) = 0 then
    definition := replace(definition, before_change, after_change);
    execute replace(definition, 'hard admission controls (20/user,', 'hard admission controls (10/user,');
  elsif cardinality(string_to_array(definition, after_change)) <> 2
     or strpos(definition, before_change) > 0 then
    raise exception 'Cambió el bloque de admisión personal del asistente';
  end if;
end
$quota$;

commit;
