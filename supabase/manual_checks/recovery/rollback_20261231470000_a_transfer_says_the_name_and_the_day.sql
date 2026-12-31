-- Vuelta atrás de 20261231470000: el nombre sale como lo manda el banco, la venta que se propone sin su día y las palabras de antes.
--   bash scripts/db/query.sh production --write --file supabase/manual_checks/recovery/rollback_20261231470000_a_transfer_says_the_name_and_the_day.sql
begin;

set local lock_timeout = '3s';

create function pg_temp.patch_function(p_function regprocedure, p_edits jsonb)
returns void
language plpgsql
as $$
declare
  v_source text := pg_get_functiondef(p_function);
  v_edit jsonb;
begin
  for v_edit in select value from jsonb_array_elements(p_edits)
  loop
    if (length(v_source) - length(replace(v_source, v_edit->>0, ''))) / length(v_edit->>0) <> 1 then
      raise exception 'patch_function: % no calza una vez con «%»', p_function, left(v_edit->>0, 80);
    end if;
    v_source := replace(v_source, v_edit->>0, v_edit->>1);
  end loop;
  execute v_source;
end;
$$;

select pg_temp.patch_function('public.bank_notice_card_internal(public.bank_notice_payments,jsonb)'::regprocedure, jsonb_build_array(
  jsonb_build_array($b$'payer', public.proper_name_internal(v_said->>'payer'),$b$, $a$'payer', v_said->>'payer',$a$)));

select pg_temp.patch_function('public.bank_notice_note_internal(uuid,uuid,uuid,jsonb,uuid)'::regprocedure, jsonb_build_array(
  jsonb_build_array($b$' · transfirió ' || public.proper_name_internal(p_notice->>'payer')$b$, $a$' · transfirió ' || (p_notice->>'payer')$a$)));

select pg_temp.patch_function('public.bank_notice_sale_internal(uuid,uuid)'::regprocedure, jsonb_build_array(
  jsonb_build_array($b$'draft', public.sales_invoice_is_unposted(sale.status), 'job_id', job.id, 'created_at', sale.created_at)$b$, $a$'draft', public.sales_invoice_is_unposted(sale.status), 'job_id', job.id)$a$)));

select pg_temp.patch_function('public.bank_notice_read_v1(uuid)'::regprocedure, jsonb_build_array(
  jsonb_build_array($b$ || jsonb_build_object(
               'why', $b$, $a$ || jsonb_build_object('created_at', other.created_at,
               'why', $a$)));

select pg_temp.patch_function('public.bank_notice_answer_internal(uuid,uuid,uuid,text,uuid,boolean)'::regprocedure, jsonb_build_array(
  jsonb_build_array($b$when lock_not_available or deadlock_detected then
        return jsonb_build_object('state', 'retry', 'words', 'No se pudo anotar · falta confirmar'$b$, $a$when lock_not_available or deadlock_detected then
        return jsonb_build_object('state', 'retry', 'words', 'No se pudo anotar. Prueba de nuevo.'$a$),
  jsonb_build_array($b$exception when lock_not_available then
  return jsonb_build_object('state', 'retry', 'words', 'No se pudo anotar · falta confirmar'$b$, $a$exception when lock_not_available then
  return jsonb_build_object('state', 'retry', 'words', 'No se pudo anotar. Prueba de nuevo.'$a$)));

drop function public.proper_name_internal(text);

commit;
