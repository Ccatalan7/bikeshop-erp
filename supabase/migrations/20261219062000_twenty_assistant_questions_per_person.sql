-- Veinte preguntas por persona en cada bloque fijo de cinco minutos.
-- Conserva el contador en curso, la cuota del taller, la concurrencia y el gasto.
-- Pruebas en supabase/tests/assistant_quota_reset.sql y ai_assistant_runtime_ledger.sql
-- Verificación en supabase/manual_checks/verification/verify_20261219062000_twenty_assistant_questions_per_person.sql
-- Vuelta atrás en supabase/manual_checks/recovery/rollback_20261219062000_twenty_assistant_questions_per_person.sql
begin;
set local lock_timeout = '5s';

-- Reconoce el bloque personal completo hasta la devolución del contador.
-- La hora de reinicio la incorporó 20261219060000. No se recrean los permisos.
do $quota$
declare
  definition text := pg_get_functiondef(
    'public.assistant_begin_run_v1(uuid,text,text,text,uuid,integer,integer,integer,text,integer)'::regprocedure);
  before_change text := $sql$where public.assistant_quota_buckets.request_count < 10
  returning true into v_admitted;
  if coalesce(v_admitted, false) is not true then
    raise exception 'Assistant request quota exceeded' using errcode = 'P0001',
      detail = 'retry_at='$sql$;
  after_change text := replace(before_change, 'request_count < 10', 'request_count < 20');
begin
  if cardinality(string_to_array(definition, before_change)) = 2
     and strpos(definition, after_change) = 0 then
    definition := replace(definition, before_change, after_change);
    execute replace(definition, 'hard admission controls (10/user,', 'hard admission controls (20/user,');
  elsif cardinality(string_to_array(definition, after_change)) <> 2
     or strpos(definition, before_change) > 0 then
    raise exception 'Cambió el bloque de admisión personal del asistente';
  end if;
end
$quota$;

commit;
