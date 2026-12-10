-- El estado de cada correo se guarda con las escrituras que lo cambian
-- (R-08, 2026-12-09).
--
-- Medido el 2026-12-09 con pg_stat_statements (5,9 días desde el reinicio del
-- 2026-12-04): el número de «Correo» (mail_counts_v2) era el tercer consumidor
-- de la base, el 6,2 % de su tiempo: 8.387 llamadas a 82,6 ms y 3.272 bloques
-- cada una. Lo pide cada ERP abierto cada 3 minutos, y cada minuto con la
-- pantalla del correo abierta. explain (analyze, buffers) de su cuerpo con
-- los datos reales: de 150 ms, 148 se iban en calcular el estado de 61
-- correos (los que pueden pedir algo y caen en las ventanas de «Para hoy» y
-- «Esperando»), 2,4 ms cada uno; las 18 transferencias solas, 41 ms. Leer los
-- 747 correos de 120 días y contar no leídos, archivados y espacios costaba
-- 1,2 + 3,5 ms.
--
-- El conteo recalculaba lo mismo en cada llamada aunque nada hubiera
-- cambiado. Y la app pregunta cada pocos minutos justamente porque el estado
-- de un correo depende de otros registros (un pago, una compra, un gasto, una
-- cartola, un pedido web, otro correo del hilo) que lo cambian sin tocar el
-- correo, y nadie avisaba.
--
-- Ahora el estado de cada correo que puede pedir algo se guarda
-- (mail_message_states) y lo mantienen las escrituras que lo cambian:
--
-- * Quien escribe sólo anota qué quedó viejo (mail_message_states_pending):
--   el correo, los de su hilo y su caso y aquellos a los que responde; o «las
--   transferencias de este taller» cuando cambia un pago, un pedido web, el
--   cliente de una factura o el nombre de un cliente; «las facturas» cuando
--   cambia una compra, un gasto o el RUT de un proveedor; «las cartolas»
--   cuando se importa una; «los reclamos» cuando se enciende o apaga una
--   casilla. Anotar no calcula nada ni espera a nadie: un pago nunca se
--   frena por el correo.
-- * Un trabajador nuevo de la pasada de cada minuto (`mail_states` en
--   work_run_internal) recalcula lo anotado con la misma regla de siempre y
--   guarda sólo lo que cambió. Lo anotado y todavía no recalculado, las listas
--   lo calculan en el momento, como antes: la respuesta nunca es vieja.
-- * Avisan por el tema de la tienda (table-changes) cada cambio de lo
--   guardado, de un correo y del encendido de una casilla. El conteo dice
--   además cuándo cambia sólo por la hora (`changes_at`: un recordatorio que
--   vence, un correo que sale de su ventana, una promoción que se archiva
--   sola). Con eso la app puede dejar de preguntar cada pocos minutos.
-- * La regla sigue teniendo un solo dueño. mail_message_state_parts_internal
--   es el cuerpo de mail_message_state_internal sin cambios y entrega sus
--   partes; el JSON que ve la app se arma igual que antes, y lo que se
--   muestra de cada correo se sigue calculando del registro cada vez (dueño,
--   2026-11-06). Lo guardado sólo decide en qué lista está y cuántos hay.
-- * Defensa, y es defensa: una vez al día (05:00 de Chile) el trabajador
--   recalcula todo lo de 120 días y anota en work_runs cuántos difirieron
--   (`drift`). Si alguna vez no es cero, falta un aviso en la lista de
--   disparadores de abajo y se arregla ahí.
--
-- Quien cambie la regla del estado (mail_message_state_parts_internal o las
-- funciones que llama) recalcula lo guardado en la misma migración:
--   perform public.mail_states_write_internal(array(<los correos>));
--
-- Al aplicarse, esta migración compara con los datos reales, antes y
-- después: el conteo (todas las casillas y cada una), «Para hoy», «Esperando»
-- y la bandeja, el resumen de la mañana y el estado de cada correo; y lo
-- guardado contra lo calculado. Si algo difiere, no se aplica.
--
-- Volver atrás: supabase/manual_checks/recovery/rollback_20261209234100_mail_state_kept_by_its_writes.sql.

begin;

-- Nadie escribe en lo que el estado lee mientras esto se compara y se
-- aplica (unos segundos, de noche): así lo de antes y lo de después miran
-- los mismos datos, y ninguna escritura cae entre la carga de lo guardado y
-- sus avisos. Si un candado no llega en 5 s, no se aplica nada.
set local lock_timeout = '5s';

lock table public.mail_mailboxes, public.mail_messages, public.sales_payments,
  public.sales_invoices, public.customers, public.online_orders,
  public.purchase_invoices, public.expenses, public.suppliers,
  public.bank_statement_imports
  in share row exclusive mode;

-- ---------------------------------------------------------------------------
-- 0. Lo que responde hoy cada lectura, antes de cambiar nada
-- ---------------------------------------------------------------------------

-- Each read, as one admin of each shop with mail. The account is only named
-- to the session for these reads and is cleared at the end.
create function pg_temp.mail_kept_answers()
returns table (shop uuid, reader text, answer text)
language plpgsql
as $answers$
declare
  v_staff record;
  v_box record;
begin
  for v_staff in
    select distinct on (p.tenant_id) p.tenant_id, p.user_id
      from public.user_profiles p
     where p.role = 'admin' and coalesce(p.is_active, true)
       and exists (select 1 from public.mail_mailboxes mb
                    where mb.tenant_id = p.tenant_id and mb.is_active)
     order by p.tenant_id, p.user_id
  loop
    perform set_config('request.jwt.claims',
      json_build_object('sub', v_staff.user_id, 'role', 'authenticated')::text, true);
    shop := v_staff.tenant_id;

    reader := 'counts';
    answer := (public.mail_counts_v2(null) - 'changes_at' - 'as_of')::text;
    return next;
    for v_box in
      select mb.address from public.mail_mailboxes mb
       where mb.tenant_id = v_staff.tenant_id and mb.is_active
       order by mb.address
    loop
      reader := 'counts ' || v_box.address;
      answer := (public.mail_counts_v2(v_box.address) - 'changes_at' - 'as_of')::text;
      return next;
      reader := 'today ' || v_box.address;
      answer := md5(public.mail_inbox_v2('today', null, null, 300, null, v_box.address)::text);
      return next;
    end loop;
    reader := 'today';
    answer := md5(public.mail_inbox_v2('today', null, null, 300, null, null)::text);
    return next;
    reader := 'waiting';
    answer := md5(public.mail_inbox_v2('waiting', null, null, 300, null, null)::text);
    return next;
    reader := 'inbox';
    answer := md5(public.mail_inbox_v2('inbox', null, null, 120, null, null)::text);
    return next;
    reader := 'archived';
    answer := md5(public.mail_inbox_v2('archived', null, null, 120, null, null)::text);
    return next;
    reader := 'morning';
    answer := public.mail_morning_summary_internal(v_staff.tenant_id)::text;
    return next;
    reader := 'states';
    select md5(string_agg(m.id::text || ':' || coalesce(public.mail_message_state_internal(m.id)::text, '-'),
                          ',' order by m.id))
      into answer
      from public.mail_messages m
     where m.tenant_id = v_staff.tenant_id;
    return next;
  end loop;
  perform set_config('request.jwt.claims', '', true);
end;
$answers$;

create temporary table mail_kept_before on commit drop as
select * from pg_temp.mail_kept_answers();

-- ---------------------------------------------------------------------------
-- 1. Lo guardado y lo anotado como viejo
-- ---------------------------------------------------------------------------

create table public.mail_message_states (
  id uuid primary key references public.mail_messages (id) on delete cascade,
  tenant_id uuid not null references public.tenants (id) on delete cascade,
  actionable boolean not null,
  action text,
  done boolean not null,
  waiting_since timestamptz,
  overdue_after_days integer,
  computed_at timestamptz not null default clock_timestamp()
);

create index mail_message_states_tenant_idx on public.mail_message_states (tenant_id);

comment on table public.mail_message_states is
  'El estado de cada correo que puede pedir algo, con que las listas y el número de «Correo» deciden (20261209234100). Lo escribe sólo el trabajador mail_states (mail_states_write_internal) con la regla de mail_message_state_parts_internal; vale para los últimos 120 días y mientras nada lo anote como viejo en mail_message_states_pending. El id es el del correo.';
comment on column public.mail_message_states.overdue_after_days is
  'Los días después de waiting_since en que un recordatorio vence. «Vencido» se calcula al leer, con la hora de ese momento: nunca se guarda.';

create table public.mail_message_states_pending (
  id bigint generated always as identity primary key,
  tenant_id uuid not null,
  message_id uuid,
  kind text,
  marked_at timestamptz not null default clock_timestamp(),
  constraint mail_message_states_pending_one_target
    check ((message_id is null) <> (kind is null))
);

create index mail_message_states_pending_message_idx
  on public.mail_message_states_pending (tenant_id, message_id) where message_id is not null;
create index mail_message_states_pending_kind_idx
  on public.mail_message_states_pending (tenant_id, kind) where kind is not null;

comment on table public.mail_message_states_pending is
  'Lo que una escritura dejó viejo en mail_message_states: un correo (message_id) o todos los correos de un tipo de un taller (kind). Mientras una fila lo nombre, las listas calculan ese estado en el momento; el trabajador mail_states lo recalcula y borra las filas que leyó (20261209234100).';

alter table public.mail_message_states enable row level security;
alter table public.mail_message_states_pending enable row level security;
revoke all on table public.mail_message_states from public, anon, authenticated, service_role;
revoke all on table public.mail_message_states_pending from public, anon, authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 2. La regla del estado, sin cambios, entrega sus partes
-- ---------------------------------------------------------------------------

create type public.mail_message_state_parts as (
  tenant_id uuid,
  actionable boolean,
  action text,
  done boolean,
  done_text text,
  done_at timestamptz,
  done_by uuid,
  waiting_since timestamptz,
  overdue_after_days integer,
  remind_to text
);

comment on type public.mail_message_state_parts is
  'Las partes del estado de un correo (mail_message_state_parts_internal): lo que mail_message_state_internal muestra y lo que mail_message_states guarda (20261209234100).';

-- El cuerpo es el de mail_message_state_internal (20261204040000) tal cual;
-- sólo cambia el final: en vez de armar el JSON, entrega las partes.
create or replace function public.mail_message_state_parts_internal(p_message_id uuid)
returns public.mail_message_state_parts
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $$
declare
  m record;
  v_folio text;
  v_row record;
  v_done boolean := false;
  v_text text;
  v_at timestamptz;
  v_who uuid;
  v_action text;
  v_actionable boolean := false;
  v_since timestamptz;
  v_days integer;
  v_remind_to text;
  v_last_in timestamptz;
  v_last_out timestamptz;
  r public.mail_message_state_parts;
begin
  -- Sólo las columnas que la regla mira. El texto del correo y su índice de
  -- búsqueda —lo pesado de la fila— no se leen aquí: los dos casos que
  -- necesitan el texto lo piden abajo, cuando les toca.
  select x.id, x.tenant_id, x.mailbox_id, x.direction, x.kind, x.facts, x.subject,
         x.from_address, x.provider_thread_id, x.rfc_message_id, x.case_key,
         x.sender_party_id, x.received_at, x.done_at, x.done_by
    into m
    from public.mail_messages x
   where x.id = p_message_id;
  if not found then return null; end if;
  v_folio := m.facts->>'folio';

  if not public.mail_can_ask_internal(m.kind, m.direction) then
    -- Una promoción, un aviso, un pedido que ya se despachó: no pide nada.
    -- Sólo puede estar «marcado como hecho» por una persona, más abajo.
    null;
  elsif m.direction = 'out' then
    -- Lo que mandamos y pide algo espera respuesta de quien lo recibió. Si
    -- después mandamos otro en el mismo hilo, el que espera es ese.
    if m.facts->'to_party'->>'type' in ('customer', 'supplier', 'courier', 'person', 'unknown', 'bank')
       and public.mail_expects_reply_internal(
             (select b.body_text from public.mail_messages b where b.id = m.id))
       -- En el hilo de un reclamo, el que espera es el reclamo.
       and not exists (
         select 1 from public.mail_messages x
          where x.tenant_id = m.tenant_id and x.kind = 'claim'
            and m.provider_thread_id is not null and x.mailbox_id = m.mailbox_id
            and x.provider_thread_id = m.provider_thread_id)
       and not exists (
         select 1 from public.mail_messages x
          where x.tenant_id = m.tenant_id and x.id <> m.id and x.direction = 'out'
            and x.received_at > m.received_at
            and ((m.provider_thread_id is not null and x.mailbox_id = m.mailbox_id
                  and x.provider_thread_id = m.provider_thread_id)
              or (m.rfc_message_id is not null
                  and (x.in_reply_to = m.rfc_message_id or m.rfc_message_id = any (x.reference_ids))))) then
      v_actionable := true;
      v_action := 'remind';
      v_since := m.received_at;
      v_days := 3;
      v_remind_to := m.facts->'to_party'->>'address';
      select min(x.received_at) into v_at
        from public.mail_messages x
       where x.tenant_id = m.tenant_id and x.direction = 'in' and x.received_at > m.received_at
         and ((m.provider_thread_id is not null and x.mailbox_id = m.mailbox_id
               and x.provider_thread_id = m.provider_thread_id)
           or (m.rfc_message_id is not null
               and (x.in_reply_to = m.rfc_message_id or m.rfc_message_id = any (x.reference_ids))));
      if v_at is not null then
        v_done := true;
        v_text := 'Ya respondieron';
      end if;
    end if;
  elsif m.kind in ('supplier_invoice', 'freight_invoice', 'service_invoice') then
    v_actionable := true;
    v_action := case when m.kind = 'supplier_invoice' then 'register_purchase' else 'register_expense' end;
    if v_folio is not null then
      select pi.id, pi.created_at, pi.created_by, pi.invoice_number into v_row
        from public.purchase_invoices pi
       where pi.tenant_id = m.tenant_id
         and regexp_replace(coalesce(pi.invoice_number, ''), '\D', '', 'g') = v_folio
         and (m.sender_party_id is null or pi.supplier_id = m.sender_party_id
              or (m.facts ? 'rut' and exists (select 1 from public.suppliers s
                    where s.id = pi.supplier_id and s.tenant_id = pi.tenant_id
                      and public.mail_rut_key_internal(s.rut) = public.mail_rut_key_internal(m.facts->>'rut'))))
       order by pi.created_at desc limit 1;
      if found then
        v_done := true; v_at := v_row.created_at; v_who := v_row.created_by;
        v_text := 'Ya registrada en Compras';
      else
        select e.id, e.created_at, e.created_by into v_row
          from public.expenses e
         where e.tenant_id = m.tenant_id
           and regexp_replace(coalesce(e.document_number, ''), '\D', '', 'g') = v_folio
         order by e.created_at desc limit 1;
        if found then
          v_done := true; v_at := v_row.created_at; v_who := v_row.created_by;
          v_text := 'Ya está en Gastos';
        end if;
      end if;
    end if;
  elsif m.kind = 'statement' then
    v_actionable := true;
    v_action := 'import_statement';
    select i.created_at, i.created_by into v_row
      from public.bank_statement_imports i
     where i.tenant_id = m.tenant_id and i.created_at >= m.received_at
     order by i.created_at limit 1;
    if found then
      v_done := true; v_at := v_row.created_at; v_who := v_row.created_by;
      v_text := 'Ya importada en Conciliación';
    end if;
  elsif m.kind = 'transfer' then
    v_actionable := true;
    v_action := 'register_payment';
    -- Hecho sólo si calzan el monto y el nombre de quien transfiere: un pago
    -- del mismo monto de otra persona no prueba nada (dueño, 2026-11-06:
    -- nunca esconder algo que falta hacer). Sin nombre, queda para elegir.
    if (m.facts->>'amount') is not null and nullif(m.facts->>'payer', '') is not null then
      select sp.created_at, coalesce(c.name, '') as who into v_row
        from public.sales_payments sp
        join public.sales_invoices si on si.id = sp.invoice_id and si.tenant_id = sp.tenant_id
        left join public.customers c on c.id = si.customer_id and c.tenant_id = si.tenant_id
       where sp.tenant_id = m.tenant_id and sp.deleted_at is null
         and sp.amount = (m.facts->>'amount')::numeric
         and sp.date >= m.received_at - interval '3 days'
         and sp.date < m.received_at + interval '10 days'
         and public.mail_names_match_internal(m.facts->>'payer', c.name)
       order by abs(extract(epoch from (sp.created_at - m.received_at))) limit 1;
      if found then
        v_done := true; v_at := v_row.created_at;
        v_text := 'Ya registrado: pago de ' || v_row.who;
      else
        select o.paid_at, o.order_number into v_row
          from public.online_orders o
         where o.tenant_id = m.tenant_id and coalesce(o.is_test, false) = false
           and o.total = (m.facts->>'amount')::numeric and o.paid_at is not null
           and o.paid_at between m.received_at - interval '3 days' and m.received_at + interval '10 days'
           and public.mail_names_match_internal(m.facts->>'payer', o.customer_name)
         order by o.paid_at limit 1;
        if found then
          v_done := true; v_at := v_row.paid_at;
          v_text := 'Ya pagado: ' || v_row.order_number;
        end if;
      end if;
    end if;
  elsif m.kind = 'customer' and m.direction = 'in' then
    v_actionable := true;
    v_action := 'reply';
    select x.received_at into v_at from public.mail_messages x
     where x.mailbox_id = m.mailbox_id and x.provider_thread_id = m.provider_thread_id
       and x.direction = 'out' and x.received_at > m.received_at
     order by x.received_at limit 1;
    if v_at is not null then
      v_done := true; v_text := 'Ya respondido';
    end if;
  elsif m.kind = 'claim' then
    -- Un reclamo sigue abierto hasta que una persona lo cierra. De quién es
    -- el turno lo dice su último correo: si lo escribimos nosotros, o si lo
    -- último de ellos es un acuse («caso registrado», «estamos revisando»),
    -- esperamos novedades; si ellos respondieron, nos toca responder.
    -- Cuenta sólo el último correo de ellos: los anteriores son la historia.
    select max(x.received_at) filter (where x.direction = 'in'),
           max(x.received_at) filter (where x.direction = 'out'),
           max(x.received_at)
      into v_last_in, v_last_out, v_since
      from public.mail_messages x
      join public.mail_mailboxes mb on mb.id = x.mailbox_id and mb.is_active
     where x.tenant_id = m.tenant_id
       and (x.id = m.id or (m.case_key is not null and x.case_key = m.case_key)
            or (m.provider_thread_id is not null and x.mailbox_id = m.mailbox_id
                and x.provider_thread_id = m.provider_thread_id));
    if m.received_at >= v_last_in then
      v_actionable := true;
      if (v_last_out is not null and v_last_out > m.received_at)
         or public.mail_is_acknowledgment_internal(
              m.subject, (select b.body_text from public.mail_messages b where b.id = m.id)) then
        v_action := 'remind';
        v_days := 5;
        -- A una dirección de no responder no se le manda el recordatorio.
        v_remind_to := case when split_part(m.from_address, '@', 1) ~ '^(no-?reply|noreply|no_responder|no-responder|donotreply)'
                            then null else m.from_address end;
      else
        v_action := 'reply';
        v_since := null;
      end if;
    end if;
  elsif m.kind in ('review', 'shipment', 'security', 'supplier_order', 'web_order') then
    v_actionable := m.kind in ('review', 'security');
    v_action := case m.kind when 'review' then 'reply_review' when 'security' then 'review' else null end;
  end if;

  if not v_done and m.done_at is not null then
    v_done := true; v_at := m.done_at; v_who := m.done_by; v_text := 'Marcado como hecho';
  end if;

  r.tenant_id := m.tenant_id;
  r.actionable := v_actionable;
  r.action := v_action;
  r.done := v_done;
  r.done_text := v_text;
  r.done_at := v_at;
  r.done_by := v_who;
  r.waiting_since := v_since;
  r.overdue_after_days := v_days;
  r.remind_to := v_remind_to;
  return r;
end;
$$;

comment on function public.mail_message_state_parts_internal(uuid) is
  'La regla del estado de un correo (qué pide, si ya está hecho, desde cuándo se espera): el cuerpo de mail_message_state_internal hasta 20261204040000, que ahora entrega sus partes. La usan el JSON que ve la app (mail_message_state_internal) y lo guardado (mail_states_write_internal). Quien la cambie recalcula lo guardado en la misma migración.';

-- ---------------------------------------------------------------------------
-- 3. Lo que las listas miran del estado, y el estado como lo ve la app
-- ---------------------------------------------------------------------------

-- Las cuatro claves con que deciden las listas, y cuándo vence un
-- recordatorio. «Vencido» se calcula aquí, con la hora de la lectura.
create or replace function public.mail_list_state_json_internal(
  p_actionable boolean,
  p_action text,
  p_done boolean,
  p_waiting_since timestamptz,
  p_overdue_after_days integer
) returns jsonb
language sql
stable
parallel safe
as $$
  select jsonb_strip_nulls(jsonb_build_object(
    'actionable', p_actionable,
    'action', p_action,
    'done', p_done,
    'waiting_since', p_waiting_since,
    'overdue', case when p_waiting_since is not null and not p_done
                    then p_waiting_since < now() - make_interval(days => p_overdue_after_days) end,
    'overdue_at', case when p_waiting_since is not null and not p_done
                       then p_waiting_since + make_interval(days => p_overdue_after_days) end
  ))
$$;

comment on function public.mail_list_state_json_internal(boolean, text, boolean, timestamptz, integer) is
  'El estado como lo leen las listas (actionable, action, done, waiting_since, overdue) y cuándo vence un recordatorio (overdue_at). Una sola expresión de «vencido» para lo guardado, lo calculado y lo que se muestra (20261209234100).';

-- El JSON de siempre, ahora armado con las partes: las mismas claves y los
-- mismos valores (la migración lo compara para cada correo).
create or replace function public.mail_message_state_internal(p_message_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $$
declare
  p public.mail_message_state_parts;
begin
  p := public.mail_message_state_parts_internal(p_message_id);
  if p.tenant_id is null then return null; end if;
  return (public.mail_list_state_json_internal(
            p.actionable, p.action, p.done, p.waiting_since, p.overdue_after_days) - 'overdue_at')
      || jsonb_strip_nulls(jsonb_build_object(
           'done_text', p.done_text,
           'done_at', p.done_at,
           'done_by', case when p.done_by is not null
                           then public.erp_actor_display_name(p.done_by, p.tenant_id) end,
           'remind_to', p.remind_to));
end;
$$;

comment on function public.mail_message_state_internal(uuid) is
  'El estado de un correo como lo muestra la app, calculado del registro cada vez (dueño, 2026-11-06). La regla vive en mail_message_state_parts_internal (20261209234100).';

-- Con qué estado deciden las listas y su número: lo guardado, salvo que sea
-- de un correo de más de 120 días, falte, o una escritura lo haya anotado
-- como viejo; entonces se calcula en el momento, como antes. Quien llama ya
-- leyó el correo y pasa su taller, su tipo y su fecha: no se vuelve a leer.
create or replace function public.mail_message_list_state_internal(
  p_message_id uuid,
  p_tenant uuid,
  p_kind text,
  p_received_at timestamptz
) returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $$
declare
  k record;
  p public.mail_message_state_parts;
begin
  if p_received_at > now() - interval '120 days'
     and not exists (
       select 1 from public.mail_message_states_pending pending
        where pending.tenant_id = p_tenant
          and (pending.message_id = p_message_id or pending.kind = p_kind)) then
    select s.actionable, s.action, s.done, s.waiting_since, s.overdue_after_days
      into k
      from public.mail_message_states s
     where s.id = p_message_id
       and s.tenant_id = p_tenant;
    if found then
      return public.mail_list_state_json_internal(
        k.actionable, k.action, k.done, k.waiting_since, k.overdue_after_days);
    end if;
  end if;
  p := public.mail_message_state_parts_internal(p_message_id);
  if p.tenant_id is null then return null; end if;
  return public.mail_list_state_json_internal(
    p.actionable, p.action, p.done, p.waiting_since, p.overdue_after_days);
end;
$$;

comment on function public.mail_message_list_state_internal(uuid, uuid, text, timestamptz) is
  'El estado con que deciden «Para hoy», «Esperando», su número y el resumen de la mañana: lo guardado en mail_message_states, o calculado en el momento si falta, es de más de 120 días o está anotado en mail_message_states_pending (20261209234100). Recibe el taller, el tipo y la fecha del correo que ya leyó quien llama.';

-- ---------------------------------------------------------------------------
-- 4. Guardar el estado
-- ---------------------------------------------------------------------------

-- Recalcula los correos nombrados y escribe sólo lo que cambió. Lo que ya no
-- puede pedir nada, o ya no existe, deja de guardar estado.
create or replace function public.mail_states_write_internal(p_ids uuid[])
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_dropped integer;
  v_written integer;
begin
  delete from public.mail_message_states s
   where s.id = any (p_ids)
     and not exists (
       select 1 from public.mail_messages m
        where m.id = s.id and public.mail_can_ask_internal(m.kind, m.direction));
  get diagnostics v_dropped = row_count;

  insert into public.mail_message_states as s (
    id, tenant_id, actionable, action, done, waiting_since, overdue_after_days, computed_at)
  select m.id, m.tenant_id, p.actionable, p.action, p.done, p.waiting_since,
         p.overdue_after_days, clock_timestamp()
    from public.mail_messages m
   cross join lateral public.mail_message_state_parts_internal(m.id) p
   where m.id = any (p_ids)
     and public.mail_can_ask_internal(m.kind, m.direction)
  on conflict (id) do update
     set tenant_id = excluded.tenant_id,
         actionable = excluded.actionable,
         action = excluded.action,
         done = excluded.done,
         waiting_since = excluded.waiting_since,
         overdue_after_days = excluded.overdue_after_days,
         computed_at = excluded.computed_at
   where (s.tenant_id, s.actionable, s.action, s.done, s.waiting_since, s.overdue_after_days)
         is distinct from (excluded.tenant_id, excluded.actionable, excluded.action, excluded.done,
                           excluded.waiting_since, excluded.overdue_after_days);
  get diagnostics v_written = row_count;

  return jsonb_build_object('written', v_written, 'dropped', v_dropped);
end;
$$;

comment on function public.mail_states_write_internal(uuid[]) is
  'Recalcula el estado guardado de esos correos con mail_message_state_parts_internal y escribe sólo lo que cambió (20261209234100). La llaman el trabajador mail_states y la migración que cambie la regla.';

-- Lo mismo, sin que un correo que no se deja calcular frene a los demás: si
-- el lote falla, va uno por uno, y el que falla no guarda estado (las listas
-- lo calculan en el momento, como antes).
create or replace function public.mail_states_write_safely_internal(
  p_ids uuid[],
  out written integer,
  out dropped integer,
  out failed integer
)
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_out jsonb;
  v_id uuid;
begin
  written := 0;
  dropped := 0;
  failed := 0;
  begin
    v_out := public.mail_states_write_internal(p_ids);
    written := (v_out->>'written')::integer;
    dropped := (v_out->>'dropped')::integer;
    return;
  exception when others then
    null;
  end;
  foreach v_id in array p_ids loop
    begin
      v_out := public.mail_states_write_internal(array[v_id]);
      written := written + (v_out->>'written')::integer;
      dropped := dropped + (v_out->>'dropped')::integer;
    exception when others then
      delete from public.mail_message_states s where s.id = v_id;
      failed := failed + 1;
      raise warning 'mail_states: no se pudo calcular el estado de % (%)', v_id, sqlerrm;
    end;
  end loop;
end;
$$;

-- ---------------------------------------------------------------------------
-- 5. Quién avisa que un estado quedó viejo
-- ---------------------------------------------------------------------------

-- Anota los correos (o los tipos de correo de un taller) que quedaron viejos y
-- despierta al trabajador: una fila por escritura, como work_wake_from_row.
-- No se ahorra la segunda anotación de una misma transacción: si el
-- trabajador corre en ella (la pasada de cada minuto escribe), la primera ya
-- se borró y la segunda es la única que queda. Un taller sin casillas no
-- guarda estado: no se anota nada.
create or replace function public.mail_state_mark_stale_internal(
  p_tenant uuid,
  p_message_ids uuid[],
  p_kinds text[]
) returns void
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_marked integer := 0;
begin
  if p_tenant is null
     or not exists (select 1 from public.mail_mailboxes mb where mb.tenant_id = p_tenant) then
    return;
  end if;

  insert into public.mail_message_states_pending (tenant_id, message_id)
  select distinct p_tenant, x.id
    from unnest(p_message_ids) as x(id)
   where x.id is not null;
  get diagnostics v_marked = row_count;

  insert into public.mail_message_states_pending (tenant_id, kind)
  select distinct p_tenant, x.kind
    from unnest(p_kinds) as x(kind)
   where x.kind is not null;

  if v_marked > 0 or found then
    insert into public.work_wakeups (worker) values ('mail_states');
  end if;
end;
$$;

-- Los correos que pueden pedir algo y cuyo estado mira a este: los de su
-- hilo, los de su caso y aquellos a los que responde.
create or replace function public.mail_state_related_internal(
  p_tenant uuid,
  p_mailbox uuid,
  p_thread text,
  p_case text,
  p_in_reply_to text,
  p_references text[]
) returns uuid[]
language sql
stable
security definer
set search_path = pg_catalog, public
as $$
  select coalesce(array_agg(m.id), '{}'::uuid[])
    from public.mail_messages m
   where m.tenant_id = p_tenant
     and public.mail_can_ask_internal(m.kind, m.direction)
     and ((p_thread is not null and m.mailbox_id = p_mailbox and m.provider_thread_id = p_thread)
       or (p_case is not null and m.case_key = p_case)
       or (p_in_reply_to is not null and m.rfc_message_id = p_in_reply_to)
       or (coalesce(cardinality(p_references), 0) > 0 and m.rfc_message_id = any (p_references)))
$$;

-- Un registro de otra tabla: los argumentos son los tipos de correo cuyo
-- estado puede cambiar.
create or replace function public.mail_state_stale_from_row()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
begin
  if tg_op = 'DELETE' then
    perform public.mail_state_mark_stale_internal(old.tenant_id, null, tg_argv);
  else
    perform public.mail_state_mark_stale_internal(new.tenant_id, null, tg_argv);
    if tg_op = 'UPDATE' then
      if old.tenant_id is distinct from new.tenant_id then
        perform public.mail_state_mark_stale_internal(old.tenant_id, null, tg_argv);
      end if;
    end if;
  end if;
  return null;
end;
$$;

-- Un correo: él, y los que lo miran, en su versión de antes y de después.
create or replace function public.mail_state_stale_from_mail()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
begin
  if tg_op <> 'DELETE' then
    perform public.mail_state_mark_stale_internal(
      new.tenant_id,
      array[new.id] || public.mail_state_related_internal(
        new.tenant_id, new.mailbox_id, new.provider_thread_id, new.case_key,
        new.in_reply_to, new.reference_ids),
      null);
  end if;
  if tg_op = 'DELETE' then
    -- Él también: si su estado guardado no se fue con él (un arreglo con los
    -- disparadores dormidos no corre la cascada), el trabajador lo borra.
    perform public.mail_state_mark_stale_internal(
      old.tenant_id,
      array[old.id] || public.mail_state_related_internal(
        old.tenant_id, old.mailbox_id, old.provider_thread_id, old.case_key,
        old.in_reply_to, old.reference_ids),
      null);
  elsif tg_op = 'UPDATE' then
    if (old.tenant_id, old.mailbox_id, old.provider_thread_id, old.case_key, old.in_reply_to, old.reference_ids)
       is distinct from
       (new.tenant_id, new.mailbox_id, new.provider_thread_id, new.case_key, new.in_reply_to, new.reference_ids) then
      perform public.mail_state_mark_stale_internal(
        old.tenant_id,
        public.mail_state_related_internal(
          old.tenant_id, old.mailbox_id, old.provider_thread_id, old.case_key,
          old.in_reply_to, old.reference_ids),
        null);
    end if;
  end if;
  return null;
end;
$$;

-- Una casilla que se enciende o se apaga: los reclamos miran el correo de
-- las casillas encendidas, y las listas y su número cambian enteros. Avisa
-- por el tema de la tienda como broadcast_table_changes (las otras
-- escrituras de la casilla, cada dos minutos, no son de nadie que mire).
create or replace function public.mail_state_stale_from_mailbox()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
begin
  perform public.mail_state_mark_stale_internal(new.tenant_id, null, array['claim']);
  -- El mismo aviso dos veces en una transacción no dice nada nuevo
  -- (20261204130000).
  if to_regprocedure('realtime.send(jsonb,text,text,boolean)') is not null
     and not public.notice_repeats_in_transaction_internal(
           'table-changes:' || new.tenant_id::text || '|' || tg_table_name || '|' || new.id::text,
           'update') then
    perform realtime.send(
      jsonb_build_object(
        'table', tg_table_name,
        'operation', 'update',
        'count', 1,
        'rows', jsonb_build_array(jsonb_build_object('id', new.id))),
      'changed',
      'table-changes:' || new.tenant_id::text,
      true);
  end if;
  return null;
end;
$$;

-- La lista de avisos. Por fila y después de la escritura, con una condición
-- sobre columnas (la evalúa quien escribe, sin llamar funciones): sólo lo que
-- la regla del estado mira. Lo que sólo se muestra (quién registró, a qué
-- hora, el número del pedido) no está, porque no decide ninguna lista.
create trigger mail_state_stale_insert
  after insert on public.mail_messages
  for each row execute function public.mail_state_stale_from_mail();
create trigger mail_state_stale_delete
  after delete on public.mail_messages
  for each row execute function public.mail_state_stale_from_mail();
create trigger mail_state_stale_update
  after update on public.mail_messages
  for each row
  when (old.tenant_id is distinct from new.tenant_id
     or old.mailbox_id is distinct from new.mailbox_id
     or old.direction is distinct from new.direction
     or old.kind is distinct from new.kind
     or old.facts is distinct from new.facts
     or old.subject is distinct from new.subject
     or old.body_text is distinct from new.body_text
     or old.sender_party_id is distinct from new.sender_party_id
     or old.received_at is distinct from new.received_at
     or old.done_at is distinct from new.done_at
     or old.provider_thread_id is distinct from new.provider_thread_id
     or old.rfc_message_id is distinct from new.rfc_message_id
     or old.case_key is distinct from new.case_key
     or old.in_reply_to is distinct from new.in_reply_to
     or old.reference_ids is distinct from new.reference_ids)
  execute function public.mail_state_stale_from_mail();

create trigger mail_state_stale_update
  after update on public.mail_mailboxes
  for each row
  when (old.is_active is distinct from new.is_active)
  execute function public.mail_state_stale_from_mailbox();

-- Transferencias: un pago, un pedido web pagado, el cliente de una factura o
-- el nombre de un cliente.
create trigger mail_state_stale_write
  after insert or delete on public.sales_payments
  for each row execute function public.mail_state_stale_from_row('transfer');
create trigger mail_state_stale_update
  after update on public.sales_payments
  for each row
  when (old.tenant_id is distinct from new.tenant_id
     or old.amount is distinct from new.amount
     or old.date is distinct from new.date
     or old.deleted_at is distinct from new.deleted_at
     or old.invoice_id is distinct from new.invoice_id)
  execute function public.mail_state_stale_from_row('transfer');

create trigger mail_state_stale_write
  after insert or delete on public.online_orders
  for each row execute function public.mail_state_stale_from_row('transfer');
create trigger mail_state_stale_update
  after update on public.online_orders
  for each row
  when (old.tenant_id is distinct from new.tenant_id
     or old.total is distinct from new.total
     or old.paid_at is distinct from new.paid_at
     or old.customer_name is distinct from new.customer_name
     or old.is_test is distinct from new.is_test)
  execute function public.mail_state_stale_from_row('transfer');

create trigger mail_state_stale_delete
  after delete on public.sales_invoices
  for each row execute function public.mail_state_stale_from_row('transfer');
create trigger mail_state_stale_update
  after update on public.sales_invoices
  for each row
  when (old.tenant_id is distinct from new.tenant_id
     or old.customer_id is distinct from new.customer_id)
  execute function public.mail_state_stale_from_row('transfer');

create trigger mail_state_stale_delete
  after delete on public.customers
  for each row execute function public.mail_state_stale_from_row('transfer');
create trigger mail_state_stale_update
  after update on public.customers
  for each row
  when (old.tenant_id is distinct from new.tenant_id
     or old.name is distinct from new.name)
  execute function public.mail_state_stale_from_row('transfer');

-- Facturas de proveedor, fletes y servicios: una compra, un gasto o el RUT de
-- un proveedor.
create trigger mail_state_stale_write
  after insert or delete on public.purchase_invoices
  for each row execute function public.mail_state_stale_from_row(
    'supplier_invoice', 'freight_invoice', 'service_invoice');
create trigger mail_state_stale_update
  after update on public.purchase_invoices
  for each row
  when (old.tenant_id is distinct from new.tenant_id
     or old.invoice_number is distinct from new.invoice_number
     or old.supplier_id is distinct from new.supplier_id)
  execute function public.mail_state_stale_from_row(
    'supplier_invoice', 'freight_invoice', 'service_invoice');

create trigger mail_state_stale_write
  after insert or delete on public.expenses
  for each row execute function public.mail_state_stale_from_row(
    'supplier_invoice', 'freight_invoice', 'service_invoice');
create trigger mail_state_stale_update
  after update on public.expenses
  for each row
  when (old.tenant_id is distinct from new.tenant_id
     or old.document_number is distinct from new.document_number)
  execute function public.mail_state_stale_from_row(
    'supplier_invoice', 'freight_invoice', 'service_invoice');

create trigger mail_state_stale_delete
  after delete on public.suppliers
  for each row execute function public.mail_state_stale_from_row(
    'supplier_invoice', 'freight_invoice', 'service_invoice');
create trigger mail_state_stale_update
  after update on public.suppliers
  for each row
  when (old.tenant_id is distinct from new.tenant_id
     or old.rut is distinct from new.rut)
  execute function public.mail_state_stale_from_row(
    'supplier_invoice', 'freight_invoice', 'service_invoice');

-- Cartolas: una importación.
create trigger mail_state_stale_write
  after insert or delete on public.bank_statement_imports
  for each row execute function public.mail_state_stale_from_row('statement');
create trigger mail_state_stale_update
  after update on public.bank_statement_imports
  for each row
  when (old.tenant_id is distinct from new.tenant_id
     or old.created_at is distinct from new.created_at)
  execute function public.mail_state_stale_from_row('statement');

-- Quien mira el correo se entera de lo que cambia por el tema de la tienda,
-- como de las otras tablas que la app muestra en vivo (20261204090000).
create trigger table_changes_broadcast_insert after insert on public.mail_messages
  referencing new table as changed_rows
  for each statement execute function public.broadcast_table_changes();
create trigger table_changes_broadcast_update after update on public.mail_messages
  referencing new table as changed_rows
  for each statement execute function public.broadcast_table_changes();
create trigger table_changes_broadcast_delete after delete on public.mail_messages
  referencing old table as changed_rows
  for each statement execute function public.broadcast_table_changes();

create trigger table_changes_broadcast_insert after insert on public.mail_message_states
  referencing new table as changed_rows
  for each statement execute function public.broadcast_table_changes();
create trigger table_changes_broadcast_update after update on public.mail_message_states
  referencing new table as changed_rows
  for each statement execute function public.broadcast_table_changes();
create trigger table_changes_broadcast_delete after delete on public.mail_message_states
  referencing old table as changed_rows
  for each statement execute function public.broadcast_table_changes();

-- ---------------------------------------------------------------------------
-- 6. El trabajador
-- ---------------------------------------------------------------------------

-- La revisión de cada día: a las 05:00 de Chile del día siguiente a la
-- última anotada en work_runs; sin ninguna, las primeras 05:00 que vengan
-- (la migración ya comparó todo al aplicarse).
create or replace function public.mail_states_verify_due_internal(p_now timestamptz)
returns timestamptz
language sql
stable
security definer
set search_path = pg_catalog, public
as $$
  select (date_trunc('day', coalesce(max(r.ran_at), p_now - interval '5 hours') at time zone 'America/Santiago')
            + interval '1 day 5 hours') at time zone 'America/Santiago'
    from public.work_runs r
   where r.worker = 'mail_states'
     and r.outcome ? 'verified'
$$;

-- Cuándo tiene que mirar otra vez: ahora, si queda algo anotado; si no, a la
-- hora de la revisión del día.
create or replace function public.mail_states_next_due_internal(p_now timestamptz)
returns timestamptz
language sql
stable
security definer
set search_path = pg_catalog, public
as $$
  select least(
    (select p_now where exists (select 1 from public.mail_message_states_pending)),
    public.mail_states_verify_due_internal(p_now))
$$;

create or replace function public.mail_states_settle_v1()
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_marks bigint[];
  v_targets uuid[];
  v_written integer := 0;
  v_dropped integer := 0;
  v_failed integer := 0;
  v_aged integer;
  v_result jsonb;
  w record;
begin
  -- Lo anotado hasta ahora, por su número: lo que se anote mientras tanto
  -- queda para la vuelta siguiente.
  select array_agg(p.id order by p.id) into v_marks
    from (select pending.id
            from public.mail_message_states_pending pending
           order by pending.id
           limit 5000) p;

  if v_marks is not null then
    select array_agg(distinct t.id) into v_targets
      from (
        select pending.message_id as id
          from public.mail_message_states_pending pending
         where pending.id = any (v_marks)
           and pending.message_id is not null
        union all
        select m.id
          from public.mail_message_states_pending pending
          join public.mail_messages m
            on m.tenant_id = pending.tenant_id and m.kind = pending.kind
         where pending.id = any (v_marks)
           and pending.kind is not null
           and m.received_at > now() - interval '120 days'
      ) t;

    select * into w from public.mail_states_write_safely_internal(coalesce(v_targets, '{}'::uuid[]));
    v_written := w.written;
    v_dropped := w.dropped;
    v_failed := w.failed;

    delete from public.mail_message_states_pending pending where pending.id = any (v_marks);
  end if;

  v_result := jsonb_build_object(
    'marks', coalesce(cardinality(v_marks), 0),
    'written', v_written,
    'dropped', v_dropped,
    'failed', v_failed);

  -- Defensa, y es defensa: una vez al día se recalcula todo lo de 120 días.
  -- Lo que cambie es un estado que ninguna escritura anotó (`drift`): falta
  -- un aviso en la lista de disparadores. Lo que salió de los 120 días deja
  -- de guardarse: ninguna lista lo lee.
  if public.mail_states_verify_due_internal(clock_timestamp()) <= clock_timestamp() then
    delete from public.mail_message_states s
     using public.mail_messages m
     where m.id = s.id
       and m.received_at <= now() - interval '120 days';
    get diagnostics v_aged = row_count;

    select array_agg(x.id) into v_targets
      from (
        select m.id
          from public.mail_messages m
         where m.received_at > now() - interval '120 days'
           and public.mail_can_ask_internal(m.kind, m.direction)
        union
        select s.id from public.mail_message_states s
      ) x;

    select * into w from public.mail_states_write_safely_internal(coalesce(v_targets, '{}'::uuid[]));
    v_result := v_result || jsonb_build_object(
      'verified', coalesce(cardinality(v_targets), 0),
      'drift', w.written + w.dropped,
      'failed', v_failed + w.failed,
      'aged', v_aged);
  end if;

  return v_result;
end;
$$;

comment on function public.mail_states_settle_v1() is
  'El trabajador mail_states (20261209234100): recalcula lo anotado en mail_message_states_pending y, una vez al día, todo lo de 120 días, anotando cuántos estados difirieron (drift) en work_runs.';

-- Se suma a la pasada de cada minuto como un trabajador más: su nombre, su
-- rama y su reloj. El resto de las tres funciones queda como estaba
-- (20261204100000 y siguientes).
create or replace function public.work_workers_internal()
returns text[]
language sql
immutable
set search_path = pg_catalog
as $$
  select array[
    'catalog_search',
    'mail_states',
    'mercadopago',
    'storefront_publication',
    'supplier_orders',
    'transactional_email',
    'whatsapp_outbox',
    'workshop_notices'
  ];
$$;

create or replace function public.work_run_internal(p_worker text)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
begin
  case p_worker
    when 'catalog_search' then
      return jsonb_build_object('rebuilt', public.catalog_search_documents_refresh_v1());
    when 'mail_states' then
      return public.mail_states_settle_v1();
    when 'mercadopago' then
      return jsonb_build_object('request_id', public.invoke_mercadopago_preference_worker());
    when 'storefront_publication' then
      return jsonb_build_object('request_id', private.invoke_storefront_publication_dispatcher());
    when 'supplier_orders' then
      return public.process_supplier_order_dispatches_v1();
    when 'transactional_email' then
      return jsonb_build_object('request_id', public.invoke_transactional_email_worker());
    when 'whatsapp_outbox' then
      -- Recovery first, as in the job this replaces: what it puts back in
      -- the queue leaves in the same call.
      perform public.recover_whatsapp_outbox_v1();
      return jsonb_build_object('dispatched', public.dispatch_whatsapp_outbox_v1());
    when 'workshop_notices' then
      return public.process_workshop_customer_notices_v1();
    else
      return jsonb_build_object('unknown_worker', p_worker);
  end case;
end;
$$;

create or replace function public.work_next_due_internal(p_worker text, p_now timestamptz)
returns timestamptz
language plpgsql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $$
begin
  case p_worker
    when 'catalog_search' then
      return public.catalog_search_next_due_internal(p_now);
    when 'mail_states' then
      return public.mail_states_next_due_internal(p_now);
    when 'mercadopago' then
      return public.mercadopago_next_due_internal(p_now);
    when 'storefront_publication' then
      return public.storefront_publication_next_due_internal(p_now);
    when 'supplier_orders' then
      return public.supplier_orders_next_due_internal(p_now);
    when 'transactional_email' then
      return public.transactional_email_next_due_internal(p_now);
    when 'whatsapp_outbox' then
      return public.whatsapp_outbox_next_due_internal(p_now);
    when 'workshop_notices' then
      return public.workshop_notices_next_due_internal(p_now);
    else
      return null;
  end case;
end;
$$;

-- ---------------------------------------------------------------------------
-- 7. Las lecturas leen lo guardado
-- ---------------------------------------------------------------------------

create or replace function public.mail_counts_v2(p_mailbox text default null)
returns jsonb language plpgsql stable security definer
set search_path = pg_catalog, public
as $$
declare
  v_tenant uuid := public.mail_require_staff_internal();
  v_wanted text := nullif(lower(btrim(coalesce(p_mailbox, ''))), '');
  v_mailbox uuid;
  v_today integer;
  v_waiting integer;
  v_unread integer;
  v_archived integer;
  v_per jsonb;
  v_spaces jsonb;
  v_changes_at timestamptz;
  v_spaces_change_at timestamptz;
begin
  if v_wanted is not null then
    select mb.id into v_mailbox from public.mail_mailboxes mb
     where mb.tenant_id = v_tenant and mb.address = v_wanted and mb.is_active;
  end if;

  -- Una pasada por casilla encendida: lo de cada una para el selector y, para
  -- las pestañas, la suma (o sólo la elegida). El estado sale de lo guardado
  -- (mail_message_list_state_internal); `stated` va materializada para que
  -- cada correo se lea una vez.
  --
  -- `changes_at`: lo próximo que cambia estos números sin que nadie escriba
  -- nada. Un correo sale de la ventana de su lista (45 días «Para hoy», 120
  -- las demás), una promoción se archiva sola a los 7 días, un recordatorio
  -- vence. Todo lo demás cambia con una escritura, que avisa. `as_of` es la
  -- hora de la base: quien espera cuenta desde ahí, no con su propio reloj.
  with light as (
    select m.id, m.mailbox_id, m.kind, m.direction, m.received_at, m.archived_at,
           (m.read_at is null and not m.provider_read) as unread
      from public.mail_messages m
      join public.mail_mailboxes mb on mb.id = m.mailbox_id and mb.is_active
     where m.tenant_id = v_tenant and m.received_at > now() - interval '120 days'
  ), stated as materialized (
    select l.*,
           case when public.mail_state_matters_internal(l.kind, l.direction, l.received_at, l.archived_at)
                then public.mail_message_list_state_internal(l.id, v_tenant, l.kind, l.received_at) end as st
      from light l
  ), placed as (
    select s.mailbox_id, s.kind, s.received_at, s.st,
           public.mail_in_view_internal(
             'today', s.kind, s.direction, s.received_at, s.archived_at, s.unread, s.st) as in_today,
           public.mail_in_view_internal(
             'waiting', s.kind, s.direction, s.received_at, s.archived_at, s.unread, s.st) as in_waiting,
           (s.unread and s.archived_at is null
             and s.direction = 'in' and s.kind not in ('promo', 'noise')) as in_unread,
           public.mail_in_view_internal(
             'archived', s.kind, s.direction, s.received_at, s.archived_at, s.unread, s.st) as in_archived
      from stated s
  ), per as (
    select p.mailbox_id,
           count(*) filter (where p.in_today) as today,
           count(*) filter (where p.in_waiting) as waiting,
           count(*) filter (where p.in_unread) as unread,
           count(*) filter (where p.in_archived) as archived,
           min(least(
             case when p.in_today then p.received_at + interval '45 days' end,
             case when p.in_waiting or p.in_unread or p.in_archived
                  then p.received_at + interval '120 days' end,
             case when p.kind = 'promo' and not p.in_archived
                  then p.received_at + interval '7 days' end,
             case when not p.in_today and (p.st->>'overdue_at')::timestamptz > now()
                  then (p.st->>'overdue_at')::timestamptz end)) as changes_at
      from placed p
     group by p.mailbox_id
  )
  select coalesce(sum(p.today) filter (where v_wanted is null or p.mailbox_id = v_mailbox), 0),
         coalesce(sum(p.waiting) filter (where v_wanted is null or p.mailbox_id = v_mailbox), 0),
         coalesce(sum(p.unread) filter (where v_wanted is null or p.mailbox_id = v_mailbox), 0),
         coalesce(sum(p.archived) filter (where v_wanted is null or p.mailbox_id = v_mailbox), 0),
         coalesce(jsonb_object_agg(p.mailbox_id::text, p.today), '{}'::jsonb),
         min(p.changes_at)
    into v_today, v_waiting, v_unread, v_archived, v_per, v_changes_at
    from per p;

  select coalesce(jsonb_object_agg(s.space, s.n), '{}'::jsonb), min(s.changes_at)
    into v_spaces, v_spaces_change_at
    from (
      select public.mail_space_internal(m.kind, m.sender_party_type) as space, count(*) as n,
             min(least(m.received_at + interval '60 days',
                       case when m.kind = 'promo' then m.received_at + interval '7 days' end)) as changes_at
        from public.mail_messages m
        join public.mail_mailboxes mb on mb.id = m.mailbox_id and mb.is_active
       where m.tenant_id = v_tenant and m.archived_at is null
         and (v_wanted is null or m.mailbox_id = v_mailbox)
         and not (m.kind = 'promo' and m.received_at < now() - interval '7 days')
         and m.received_at > now() - interval '60 days'
       group by 1
    ) s;

  return jsonb_build_object('today', v_today, 'waiting', v_waiting, 'unread', v_unread,
    'archived', v_archived, 'spaces', v_spaces,
    'changes_at', least(v_changes_at, v_spaces_change_at),
    'as_of', now(),
    'mailboxes', (select coalesce(jsonb_agg(jsonb_build_object(
        'address', mb.address, 'provider', mb.provider, 'last_synced_at', mb.last_synced_at,
        'error', mb.last_sync_error is not null,
        'today', coalesce((v_per->>mb.id::text)::integer, 0)) order by mb.address), '[]'::jsonb)
      from public.mail_mailboxes mb where mb.tenant_id = v_tenant and mb.is_active));
end;
$$;

create or replace function public.mail_inbox_v2(
  p_view text default 'today',
  p_space text default null,
  p_query text default null,
  p_limit integer default 120,
  p_before timestamptz default null,
  p_mailbox text default null
) returns jsonb language plpgsql stable security definer
set search_path = pg_catalog, public
as $$
declare
  v_tenant uuid := public.mail_require_staff_internal();
  v_limit integer := least(greatest(coalesce(p_limit, 120), 1), 300);
  v_query text := nullif(btrim(coalesce(p_query, '')), '');
  v_digits text := nullif(regexp_replace(coalesce(p_query, ''), '\D', '', 'g'), '');
  v_by_state boolean := coalesce(p_view in ('today', 'waiting'), false);
  v_result jsonb;
  v_mailbox uuid;
begin
  if nullif(btrim(coalesce(p_mailbox, '')), '') is not null then
    select mb.id into v_mailbox from public.mail_mailboxes mb
     where mb.tenant_id = v_tenant and mb.address = lower(btrim(p_mailbox)) and mb.is_active;
    if v_mailbox is null then return '[]'::jsonb; end if;
  end if;
  with base as (
    select m.id, m.kind, m.direction, m.received_at, m.archived_at,
           (m.read_at is null and not m.provider_read) as unread
      from public.mail_messages m
      join public.mail_mailboxes mb on mb.id = m.mailbox_id and mb.is_active
     where m.tenant_id = v_tenant
       and (v_mailbox is null or m.mailbox_id = v_mailbox)
       and (p_before is null or m.received_at < p_before)
       -- «Esperando» sólo mira lo que puede esperar: lo mandado y los reclamos.
       and (p_view is distinct from 'waiting'
            or (m.received_at > now() - interval '120 days' and (m.direction = 'out' or m.kind = 'claim')))
       -- «Para hoy» y «Esperando» miran el correo que puede pedir algo, todo
       -- el que haya: lo mismo que cuenta su número.
       and (not v_by_state
            or public.mail_state_matters_internal(m.kind, m.direction, m.received_at, m.archived_at))
       and (p_space is null or public.mail_space_internal(m.kind, m.sender_party_type) = p_space)
       and (v_query is null
            or m.search @@ websearch_to_tsquery('spanish'::regconfig, v_query)
            or m.subject ilike '%' || v_query || '%'
            or m.from_address ilike '%' || v_query || '%'
            or coalesce(m.sender_label, '') ilike '%' || v_query || '%'
            or (length(v_digits) >= 4 and (m.facts::text like '%' || v_digits || '%'
                  or regexp_replace(m.subject, '\D', '', 'g') like '%' || v_digits || '%'))
            or exists (select 1 from jsonb_array_elements(public.mail_links_json_internal(m.id)) lk
                        where lk->>'label' ilike '%' || v_query || '%'))
     order by m.received_at desc, m.id desc
     limit case when v_by_state then null else v_limit end
  ), picked as (
    -- En qué lista está cada correo lo decide su estado guardado; lo que se
    -- muestra de cada uno (mail_message_json_internal) se calcula del
    -- registro, como siempre.
    select b.id, b.received_at
      from base b
     where public.mail_in_view_internal(p_view, b.kind, b.direction, b.received_at, b.archived_at, b.unread,
             case when v_by_state then public.mail_message_list_state_internal(b.id, v_tenant, b.kind, b.received_at) end)
     order by b.received_at desc, b.id desc
     limit v_limit
  )
  select coalesce(jsonb_agg(public.mail_message_json_internal(p.id, false)
                            order by p.received_at desc, p.id desc), '[]'::jsonb)
    into v_result
    from picked p;
  return v_result;
end;
$$;

-- Lee el estado de lo que puede pedir algo, archivado o no: «transferencias
-- de las últimas 24 horas ya registradas» cuenta también las archivadas. El
-- estado, como el de las listas.
create or replace function public.mail_morning_summary_internal(p_tenant uuid)
returns jsonb language plpgsql stable security definer
set search_path = pg_catalog, public
as $$
declare
  v_tenant uuid := p_tenant;
  v_result jsonb;
begin
  with base as materialized (
    select m.id, m.received_at, m.kind, m.direction, m.facts, m.archived_at,
           (m.read_at is null and not m.provider_read) as unread,
           case when public.mail_can_ask_internal(m.kind, m.direction)
                then public.mail_message_list_state_internal(m.id, v_tenant, m.kind, m.received_at) end as st
      from public.mail_messages m
      join public.mail_mailboxes mb on mb.id = m.mailbox_id and mb.is_active
     where m.tenant_id = v_tenant and m.received_at > now() - interval '45 days'
  ), today as (
    select b.* from base b
     where public.mail_in_view_internal('today', b.kind, b.direction, b.received_at, b.archived_at, b.unread, b.st)
  ), amounts as (
    select b.*, case when coalesce(b.facts->>'amount', '') ~ '^[0-9]+(\.[0-9]+)?$'
                     then (b.facts->>'amount')::numeric end as amount
      from base b
     where b.kind = 'transfer'
  )
  select jsonb_build_object(
    'today', (select count(*) from today),
    'payments', (select count(*) from today where st->>'action' = 'register_payment'),
    'payments_since', (select min(received_at) from today where st->>'action' = 'register_payment'),
    'payments_amount', (select coalesce(sum(a.amount), 0) from amounts a
                         where public.mail_in_view_internal('today', a.kind, a.direction, a.received_at, a.archived_at, a.unread, a.st)),
    'invoices', (select count(*) from today where st->>'action' in ('register_purchase', 'register_expense')),
    'invoices_since', (select min(received_at) from today where st->>'action' in ('register_purchase', 'register_expense')),
    'statements', (select count(*) from today where st->>'action' = 'import_statement'),
    'statements_since', (select min(received_at) from today where st->>'action' = 'import_statement'),
    -- Un reclamo al que nos toca responder es un seguimiento, no un cliente:
    -- las líneas cuentan lo mismo que los grupos de «Para hoy».
    'customers', (select count(*) from today where st->>'action' = 'reply' and kind <> 'claim'),
    'customers_since', (select min(received_at) from today where st->>'action' = 'reply' and kind <> 'claim'),
    'follow_ups', (select count(*) from today where st->>'action' = 'remind' or kind = 'claim'),
    'follow_ups_since', (select min(received_at) from today where st->>'action' = 'remind' or kind = 'claim'),
    'reviews', (select count(*) from today where st->>'action' = 'reply_review'),
    'reviews_since', (select min(received_at) from today where st->>'action' = 'reply_review'),
    'security', (select count(*) from today where st->>'action' = 'review'),
    'security_since', (select min(received_at) from today where st->>'action' = 'review'),
    'transfers_24h', (select count(*) from amounts where received_at > now() - interval '24 hours'),
    'transfers_24h_amount', (select coalesce(sum(amount), 0) from amounts
                              where received_at > now() - interval '24 hours'),
    'transfers_24h_done', (select count(*) from amounts where received_at > now() - interval '24 hours'
                            and coalesce((st->>'done')::boolean, false)),
    'arrived_24h', (select count(*) from base where direction = 'in'
                     and received_at > now() - interval '24 hours' and kind not in ('promo', 'noise')),
    'archived_week', (select count(*) from base where direction = 'in'
                       and received_at > now() - interval '7 days' and kind in ('promo', 'noise'))
  ) into v_result;
  return v_result;
end;
$$;

-- ---------------------------------------------------------------------------
-- 8. Acceso: nadie de afuera llama nada de esto
-- ---------------------------------------------------------------------------

revoke all on function public.mail_message_state_parts_internal(uuid) from public, anon, authenticated, service_role;
revoke all on function public.mail_list_state_json_internal(boolean, text, boolean, timestamptz, integer) from public, anon, authenticated, service_role;
revoke all on function public.mail_message_list_state_internal(uuid, uuid, text, timestamptz) from public, anon, authenticated, service_role;
revoke all on function public.mail_states_write_internal(uuid[]) from public, anon, authenticated, service_role;
revoke all on function public.mail_states_write_safely_internal(uuid[]) from public, anon, authenticated, service_role;
revoke all on function public.mail_state_mark_stale_internal(uuid, uuid[], text[]) from public, anon, authenticated, service_role;
revoke all on function public.mail_state_related_internal(uuid, uuid, text, text, text, text[]) from public, anon, authenticated, service_role;
revoke all on function public.mail_state_stale_from_row() from public, anon, authenticated, service_role;
revoke all on function public.mail_state_stale_from_mail() from public, anon, authenticated, service_role;
revoke all on function public.mail_state_stale_from_mailbox() from public, anon, authenticated, service_role;
revoke all on function public.mail_states_verify_due_internal(timestamptz) from public, anon, authenticated, service_role;
revoke all on function public.mail_states_next_due_internal(timestamptz) from public, anon, authenticated, service_role;
revoke all on function public.mail_states_settle_v1() from public, anon, authenticated, service_role;
revoke all on function public.mail_message_state_internal(uuid) from public, anon, authenticated, service_role;
revoke all on function public.mail_morning_summary_internal(uuid) from public, anon, authenticated;
revoke all on function public.mail_inbox_v2(text, text, text, integer, timestamptz, text) from public, anon;
grant execute on function public.mail_inbox_v2(text, text, text, integer, timestamptz, text) to authenticated;
revoke all on function public.mail_counts_v2(text) from public, anon;
grant execute on function public.mail_counts_v2(text) to authenticated;

-- ---------------------------------------------------------------------------
-- 9. Lo guardado, por primera vez: todo lo que puede pedir algo en 120 días
-- ---------------------------------------------------------------------------

select public.mail_states_write_internal(array(
  select m.id from public.mail_messages m
   where m.received_at > now() - interval '120 days'
     and public.mail_can_ask_internal(m.kind, m.direction)));

-- La primera revisión del trabajador, en el minuto siguiente: tiene que dar
-- cero diferencias.
insert into public.work_wakeups (worker) values ('mail_states');

-- ---------------------------------------------------------------------------
-- 10. Las mismas respuestas, con los datos reales
-- ---------------------------------------------------------------------------

do $compare$
declare
  v_missing integer;
  v_apart integer;
  v_kept integer;
  v_changed text;
begin
  -- Todo lo que puede pedir algo en 120 días quedó guardado, igual a lo que
  -- calcula la regla.
  select count(*) into v_missing
    from public.mail_messages m
   where m.received_at > now() - interval '120 days'
     and public.mail_can_ask_internal(m.kind, m.direction)
     and not exists (select 1 from public.mail_message_states s where s.id = m.id);
  select count(*) into v_apart
    from public.mail_message_states s
   cross join lateral public.mail_message_state_parts_internal(s.id) p
   where (s.tenant_id, s.actionable, s.action, s.done, s.waiting_since, s.overdue_after_days)
         is distinct from (p.tenant_id, p.actionable, p.action, p.done, p.waiting_since, p.overdue_after_days);
  select count(*) into v_kept from public.mail_message_states;
  if v_missing > 0 or v_apart > 0 then
    raise exception 'mail_states: % sin guardar y % distintos de la regla', v_missing, v_apart;
  end if;

  -- Cada lectura responde lo mismo que antes.
  select string_agg(coalesce(b.reader, a.reader), ', ')
    into v_changed
    from mail_kept_before b
    full join pg_temp.mail_kept_answers() a
      on a.shop = b.shop and a.reader = b.reader
   where a.answer is distinct from b.answer;
  if v_changed is not null then
    raise exception 'mail_states: cambió la respuesta de %', v_changed;
  end if;
  -- Una base sin correo (la copia de la forma de producción, sin filas) no
  -- tiene nada que comparar; en producción el read-back exige que lo haya.
  if not exists (select 1 from mail_kept_before) then
    raise notice 'mail_states: ningún taller con correo para comparar';
  end if;

  raise notice 'mail_states: % estados guardados; % lecturas iguales a las de antes',
    v_kept, (select count(*) from mail_kept_before);
end;
$compare$;

commit;
