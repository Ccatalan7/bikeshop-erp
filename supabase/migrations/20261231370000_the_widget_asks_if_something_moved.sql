-- El widget «Ingresos y gastos» casi en vivo (dueño, 2026-12-30: «casi en vivo», «sin gastar muchos recursos ni
-- batería»). El teléfono miraba cada 10 minutos y cada mirada rehacía los 12 meses: 140 ms y 7.300 páginas. Ahora
-- mira apenas se prende la pantalla y cada minuto con ella prendida, y pregunta con la marca de lo que ya muestra: si
-- no se movió plata, la respuesta es la hora y nada más.
--
-- De paso, un anticipo a un proveedor también es plata que sale (`supplier_money_out`) y no le avisaba al widget.

begin;

set local lock_timeout = '3s';

-- La marca de unas cifras: el día del taller y, en cada tabla de donde salen, cuántas filas hay y cuándo cambió la
-- última. Una fila borrada cambia la cuenta.
create or replace function public.finance_widget_mark_internal_v1(p_tenant uuid, p_today date)
returns text
language sql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  select md5(concat_ws('|',
    to_char(p_today, 'YYYY-MM-DD'),
    (select concat(count(*), '/', extract(epoch from max(updated_at))) from public.sales_payments where tenant_id = p_tenant),
    (select concat(count(*), '/', extract(epoch from max(updated_at))) from public.purchase_payments where tenant_id = p_tenant),
    (select concat(count(*), '/', extract(epoch from max(updated_at))) from public.supplier_advances where tenant_id = p_tenant),
    (select concat(count(*), '/', extract(epoch from max(updated_at))) from public.expense_payments where tenant_id = p_tenant),
    (select concat(count(*), '/', extract(epoch from max(updated_at))) from public.expenses where tenant_id = p_tenant),
    (select concat(count(*), '/', extract(epoch from max(updated_at))) from public.employee_advances where tenant_id = p_tenant)))
$function$;
revoke all on function public.finance_widget_mark_internal_v1(uuid, date) from public, anon, authenticated;
comment on function public.finance_widget_mark_internal_v1(uuid, date) is
  'La marca de las cifras del widget: cambia si se movió plata o si cambió el día del taller.';

-- Una sola función con la marca opcional. Dos con el mismo nombre dejan a PostgREST sin saber cuál llamar, y los
-- teléfonos que todavía no se actualizan preguntan sin marca y reciben las cifras completas, como siempre.
drop function public.finance_widget_read_v1(text);
create function public.finance_widget_read_v1(p_key text, p_mark text default null)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
declare
  v_device record;
  v_today date;
  v_mark text;
begin
  if coalesce(p_key, '') !~ '^[0-9a-f]{64}$' then
    return null;
  end if;
  select d.id, d.tenant_id, d.user_id, d.seen_at into v_device
    from public.finance_widget_devices d
   where d.key_hash = encode(sha256(convert_to(p_key, 'UTF8')), 'hex') and d.ended_at is null;
  if not found then
    return null;
  end if;
  perform set_config('request.jwt.claim.sub', v_device.user_id::text, true);
  perform set_config('request.jwt.claims',
    jsonb_build_object('sub', v_device.user_id, 'role', 'authenticated')::text, true);
  if public.erp_member_tenant_id() is distinct from v_device.tenant_id
     or not public.can_manage_tenant_payroll(v_device.tenant_id) then
    update public.finance_widget_devices set ended_at = now() where id = v_device.id;
    return null;
  end if;
  if v_device.seen_at is null or v_device.seen_at < now() - interval '1 hour' then
    update public.finance_widget_devices set seen_at = now() where id = v_device.id;
  end if;

  select (now() at time zone coalesce(nullif(btrim(t.timezone), ''), 'America/Santiago'))::date into v_today
    from public.tenants t where t.id = v_device.tenant_id;
  -- La marca se saca antes que las cifras: si entra una venta entremedio, la próxima mirada las pide de nuevo.
  v_mark := public.finance_widget_mark_internal_v1(v_device.tenant_id, v_today);
  if v_mark = p_mark then
    return jsonb_build_object('v', 3, 'same', true,
      'at', to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'));
  end if;
  return public.finance_widget_snapshot_internal_v1() || jsonb_build_object('mark', v_mark);
end
$function$;
revoke all on function public.finance_widget_read_v1(text, text) from public, authenticated;
grant execute on function public.finance_widget_read_v1(text, text) to anon;

drop trigger if exists finance_widget_money_moved on public.supplier_advances;
create trigger finance_widget_money_moved after insert or update or delete on public.supplier_advances
  for each row execute function public.finance_widget_money_moved_internal_v1();

commit;
