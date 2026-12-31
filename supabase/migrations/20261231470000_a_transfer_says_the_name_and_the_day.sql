-- Tres detalles de la transferencia por confirmar (R-353), vistos al armar la página y el aviso.
--
-- 1. Dos de cada tres bancos mandan el nombre entero en mayúsculas, y así salía en el aviso, en la página, en «Hoy» y en el pago.
--    Ahora sale como nombre. Para saber de quién es se compara como siempre: eso no miraba las mayúsculas.
-- 2. La página muestra de qué día es cada venta, y la que se propone venía sin su día.
-- 3. Cuando otra persona tiene tomada la venta, el aviso dice en qué quedó («falta confirmar») y no le da una orden a nadie.
--
-- Prueba: supabase/tests/a_transfer_asks_the_phone.sql. Contrato: docs/architecture/bank-reconciliation-contract.md, «A transfer asks the phone».
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231470000_a_transfer_says_the_name_and_the_day.sql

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

-- «ANA LUZ DE LA PEÑA» → «Ana Luz de la Peña». El que ya viene escrito con minúsculas queda como lo escribió su dueño.
create function public.proper_name_internal(p_name text)
returns text
language sql
immutable
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  select case when p_name = upper(p_name) and p_name <> lower(p_name) then (
    select string_agg(case
             when part.word = 'spa' then 'SpA'
             when part.word in ('eirl', 'e.i.r.l.', 's.a.') then upper(part.word)
             when part.n > 1 and part.word in ('de', 'del', 'la', 'las', 'los', 'y') then part.word
             else initcap(part.word) end, ' ' order by part.n)
      from regexp_split_to_table(btrim(lower(p_name)), '\s+') with ordinality part(word, n))
  else p_name end
$$;
revoke all on function public.proper_name_internal(text) from public, anon, authenticated, service_role;

-- El aviso, la página y «Hoy» salen de la misma tarjeta.
select pg_temp.patch_function('public.bank_notice_card_internal(public.bank_notice_payments,jsonb)'::regprocedure, jsonb_build_array(
  jsonb_build_array($a$'payer', v_said->>'payer',$a$, $b$'payer', public.proper_name_internal(v_said->>'payer'),$b$)));

select pg_temp.patch_function('public.bank_notice_note_internal(uuid,uuid,uuid,jsonb,uuid)'::regprocedure, jsonb_build_array(
  jsonb_build_array($a$' · transfirió ' || (p_notice->>'payer')$a$, $b$' · transfirió ' || public.proper_name_internal(p_notice->>'payer')$b$)));

select pg_temp.patch_function('public.bank_notice_sale_internal(uuid,uuid)'::regprocedure, jsonb_build_array(
  jsonb_build_array($a$'draft', public.sales_invoice_is_unposted(sale.status), 'job_id', job.id)$a$,
                    $b$'draft', public.sales_invoice_is_unposted(sale.status), 'job_id', job.id, 'created_at', sale.created_at)$b$)));

select pg_temp.patch_function('public.bank_notice_read_v1(uuid)'::regprocedure, jsonb_build_array(
  jsonb_build_array($a$ || jsonb_build_object('created_at', other.created_at,
               'why', $a$, $b$ || jsonb_build_object(
               'why', $b$)));

select pg_temp.patch_function('public.bank_notice_answer_internal(uuid,uuid,uuid,text,uuid,boolean)'::regprocedure, jsonb_build_array(
  jsonb_build_array($a$when lock_not_available or deadlock_detected then
        return jsonb_build_object('state', 'retry', 'words', 'No se pudo anotar. Prueba de nuevo.'$a$,
                    $b$when lock_not_available or deadlock_detected then
        return jsonb_build_object('state', 'retry', 'words', 'No se pudo anotar · falta confirmar'$b$),
  jsonb_build_array($a$exception when lock_not_available then
  return jsonb_build_object('state', 'retry', 'words', 'No se pudo anotar. Prueba de nuevo.'$a$,
                    $b$exception when lock_not_available then
  return jsonb_build_object('state', 'retry', 'words', 'No se pudo anotar · falta confirmar'$b$)));

commit;
