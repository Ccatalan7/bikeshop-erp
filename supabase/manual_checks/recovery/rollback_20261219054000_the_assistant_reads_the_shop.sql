-- Vuelta atrás de 20261219054000_the_assistant_reads_the_shop.sql.
-- Antes: quitar `company_settings.assistant_data_reads` y esperar a que el gateway deje de ofrecer
-- las dos herramientas (la siguiente pregunta). Apagarlo basta casi siempre; esto es para sacarlo.

begin;

set local lock_timeout = '5s';

delete from public.company_settings where key = 'assistant_data_reads';

drop function if exists assistant_runtime.assistant_query_data_v2(text, text, text);
drop function if exists assistant_runtime.assistant_open_data_query_v2(text, text, text);
drop function if exists public.assistant_explore_data_v1(text[], text[]);
drop function if exists assistant_runtime.require_data_reads_internal_v1();
drop function if exists assistant_runtime.data_calculations_internal_v1();
drop function if exists assistant_runtime.data_table_internal_v1(text);
drop function if exists assistant_runtime.data_hidden_pattern_internal_v1();
drop function if exists assistant_runtime.data_secret_pattern_internal_v1();
drop table if exists assistant_runtime.data_queries;

-- La firma y la capacidad, como estaban. El contrato de recibos se queda: dos filas sin uso.
do $restore$
declare
  v_definition text;
  v_from integer;
  v_to integer;
begin
  v_definition := pg_get_functiondef(
    'assistant_runtime.assistant_verify_attestation_internal_v1(text,text,text,text)'::regprocedure);
  if position(', ''assistant_query_data_v2''' in v_definition) > 0 then
    execute replace(v_definition, ', ''assistant_query_data_v2''', '');
  end if;

  v_definition := pg_get_functiondef('public.assistant_current_authority_internal_v1()'::regprocedure);
  -- El bloque va después de la huella desde 20261219055000; antes, iba justo antes.
  v_from := position('  if capabilities ?& array[' in v_definition);
  v_to := v_from + position('  end if;' in substr(v_definition, v_from)) + length('  end if;');
  if position('ai.read.data' in v_definition) > 0 then
    if v_from = 0 or position('ai.read.data' in substr(v_definition, v_from, v_to - v_from)) = 0 then
      raise exception 'The assistant authority changed, review before restoring';
    end if;
    execute left(v_definition, v_from - 1) || substr(v_definition, v_to);
  end if;
end;
$restore$;

comment on function public.mechanic_job_next_steps_v1(uuid[]) is null;

commit;
