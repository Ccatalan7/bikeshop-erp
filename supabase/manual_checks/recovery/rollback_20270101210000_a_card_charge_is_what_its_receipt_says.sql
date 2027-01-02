-- Vuelve las tres funciones a como estaban antes de 20270101210000. Los gastos anotados y sus enlaces al correo se quedan.
begin;
create function pg_temp.patch_function(p_function regprocedure, p_edits jsonb)
returns void language plpgsql as $$
declare
  v_source text := pg_get_functiondef(p_function);
  v_edit jsonb;
begin
  for v_edit in select value from jsonb_array_elements(p_edits) loop
    if (length(v_source) - length(replace(v_source, v_edit->>0, ''))) / length(v_edit->>0) <> 1 then
      raise exception 'patch_function: % no calza una vez con «%»', p_function, left(v_edit->>0, 80);
    end if;
    v_source := replace(v_source, v_edit->>0, v_edit->>1);
  end loop;
  execute v_source;
end
$$;
select pg_temp.patch_function('public.bank_prepare_internal(public.bank_autopilot_jobs)'::regprocedure, jsonb_build_array(jsonb_build_array(
$old$  -- Los cargos que tienen su recibo en el correo se anotan antes de mirar (20270101210000).
  if j.mode='on' then perform public.bank_note_service_charges_internal(j.tenant_id,j.account_id); end if;
$old$, '')));
select pg_temp.patch_function((select oid::regprocedure from pg_proc where pronamespace = 'public'::regnamespace
    and proname = 'mail_message_state_parts_internal'), jsonb_build_array(jsonb_build_array(
$old$    select e.id, e.created_at, e.created_by into v_row
      from public.mail_message_links l
      join public.expenses e on e.id = l.record_id and e.tenant_id = m.tenant_id
     where l.message_id = m.id and l.record_type = 'expense' and e.posting_status = 'posted'
     order by e.created_at desc limit 1;
    if found then
      v_done := true; v_at := v_row.created_at; v_who := v_row.created_by;
      v_text := 'Ya está en Gastos';
    elsif v_folio is not null then$old$,
$new$    if v_folio is not null then$new$)));
select pg_temp.patch_function('public.mail_extract_facts_internal(text,text,text)'::regprocedure, jsonb_build_array(jsonb_build_array(
$old$  -- El recibo de un servicio que se cobra solo: cuánto y de qué días (20270101210000).
  if public.mail_service_charge_internal(p_body, p_from_address) is not null then
    v_facts := v_facts || jsonb_build_object('charge', public.mail_service_charge_internal(p_body, p_from_address));
  end if;

$old$, '')));
drop function public.bank_note_service_charges_internal(uuid, uuid);
drop function public.service_charge_note_internal(uuid, uuid, numeric, date);
drop function public.service_charge_words_internal(jsonb);
drop function public.mail_service_charge_internal(text, text);
commit;
