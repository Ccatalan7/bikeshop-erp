-- «Hoy» pesa lo que muestra: cada cosa lleva sus puntos y sus razones, y cada lectura deja su foto.
--
-- El dueño (2026-12-29): «qué tan gravitante es realmente todo lo que dice que hay por hacer. De qué forma
-- prioriza o pondera las cosas». El orden era un número fijo por tipo y después la hora: casi no le ganaba al
-- azar cuando se miraba, cada media hora, cuántas de las cinco primeras se hacían ese día.
--
-- Cómo pesa (`agent_today_points_internal`), sin llamar a ningún modelo:
--   - primero, un compromiso que se queda sin tiempo: la hora prometida menos lo que falta de trabajo;
--   - después, puntos por razón: quién espera y desde cuándo, si se le prometió, si ya pagó, si es un reclamo,
--     cuántos trabajos detiene, si vence;
--   - la plata desempata, hasta 12 puntos. No manda: una factura grande que no pasa nada si espera no va arriba.
--   - lo que nadie espera y lleva tres días a la vista sin que nadie lo toque, baja. Lo que alguien espera, no.
-- Las razones salen de los mismos puntos: lo que se lee en la fila es lo que la puso ahí.
--
-- Parte en sombra (`company_settings.agent_today_weight_mode`: `off`, `shadow`, `on`; sin ajuste, `shadow`): la lista
-- sale en el orden de siempre, cada fila lleva su `weight` y cada media hora se guarda, por persona, el lugar que
-- tuvo y el que habría tenido (`agent_today_photos`). `agent_today_exam_internal` compara los dos órdenes con lo que
-- de verdad se hizo.
--
-- Contrato: docs/architecture/hoy-stock-y-precios.md «Hoy».
-- Prueba: supabase/tests/today_weighs_what_it_shows.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231000000_today_weighs_what_it_shows.sql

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

-- 1. La foto de cada lectura ----------------------------------------------------------------------------------

create table public.agent_today_photos (
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  viewer uuid not null,
  -- El comienzo de la media hora: una foto por persona y por media hora.
  slot timestamptz not null,
  taken_at timestamptz not null default clock_timestamp(),
  day date not null,
  -- Quiénes habían marcado su entrada: con una persona sola, todo lo del taller es suyo.
  people uuid[] not null default '{}',
  -- [{k: llave, t: tipo, g: grupo, o: lugar que tuvo, n: lugar que habría tenido, w: peso, y: [razones]}]
  rows jsonb not null,
  primary key (tenant_id, viewer, slot),
  constraint agent_today_photos_rows check (jsonb_typeof(rows) = 'array')
);
create index agent_today_photos_day on public.agent_today_photos (tenant_id, day);
comment on table public.agent_today_photos is
  'Qué lugar tuvo cada cosa de «Hoy» y cuál le daba su peso, cada media hora y por persona. Con agent_today_items dice qué orden acierta más.';
alter table public.agent_today_photos enable row level security;
revoke all on public.agent_today_photos from public, anon, authenticated;
grant all on public.agent_today_photos to service_role;

do $policy$
declare
  source text := pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure);
  anchor text := '''agent_today_items''';
begin
  if source like '%agent_today_photos%' then return; end if;
  if cardinality(string_to_array(source, anchor)) <> 2 then
    raise exception 'Revisar la política de recuperación del taller';
  end if;
  execute replace(source, anchor, anchor || ', ''agent_today_photos''');
end
$policy$;

create function public.agent_today_weight_mode_internal(p_tenant_id uuid)
returns text
language sql
stable
set search_path to 'pg_catalog', 'public'
as $$
  select coalesce((select lower(btrim(s.value)) from public.company_settings s
    where s.tenant_id = p_tenant_id and s.key = 'agent_today_weight_mode'
      and lower(btrim(s.value)) in ('off', 'shadow', 'on')), 'shadow')
$$;

-- 2. ¿Ese mensaje pide algo? ----------------------------------------------------------------------------------

-- 1 pide algo · 0,6 no se sabe (un audio, un «hola») · 0,2 avisa que viene · 0 no espera nada.
-- `agent_today_is_question_internal` decide si algo queda sin responder y prefiere pasarse; aquí se decide cuánto
-- pesa. «Impeque», «voy en camino» y el saludo automático del WhatsApp de una empresa no son una persona esperando.
create function public.agent_today_asks_internal(p_text text)
returns numeric
language sql
stable
set search_path to 'pg_catalog', 'public'
as $$
  select case
    when f.t !~ '[a-z0-9]' then 0
    when f.t ~ 'gracias por (comunicart|contactar|escribir)|te responderemos|mensaje automatico|en este momento no (podemos|estamos)' then 0
    when f.t ~ ('^\W*((muchas|muchisimas|mil|si+|ya+p?|bueno|gracia+s+|agradecid[oa]s?|ok|oka|okey|okay|vale|dale|perfecto|perfe|listo|'
                || 'genial+|buenisimo|excelente|super|impeque|impecable|igual|igualmente|de nada|claro|buenas noches|saludos|slds|sldos|'
                || 'salu2|chao|chau|adios|nos vemos|pronto|hasta luego|hasta pronto|un abrazo|abrazos?|se notaba|entiendo|de todos modos|'
                || 'sticker|demosle|apruebo|acepto|las condiciones|revisar y aprobar|no hay problema|quedo|qued[oa]|muy bien|bien|suave|'
                || 'compa|amigos?|chiquillos|cabros|por (el|la|los|todo|avisar|tu|su) ?\w*)\W*)+$') then 0
    when f.t ~ '[?¿]' or f.t ~ '\m(que hora|precio|cuanto|cuanta|cuesta|costo|costaria|valor|para cuando)\M' then 1
    when f.t ~ '\m(voy|vamos|ire|vaya|pasare|paso|pasar|llego|en camino|a buscar|la busco|alcanzo)\M' then 0.2
    when f.t ~ ('\m(tienen?|tendran?|hay|habra|h?abren|abiertos?|abrieron|atienden|atencion|horario|quisiera|queria|quiero|necesito|'
                || 'podrian?|pueden?|puede|me daria|consulta|consultar|pregunta|preguntar|problemas?|dudas?|reclamo|saber|novedades|'
                || 'diagnostico|presupuesto|cotizar|cotizacion|cambiar|cambien|arreglar|arreglen|arregle|saquen|saquenla)\M') then 1
    else 0.6 end
    from (select public.mail_fold_internal(coalesce(p_text, '')) as t) f
$$;

-- 3. Cuántos días lleva a la vista sin que nadie la toque -----------------------------------------------------

-- Lo que cada semana estrena llave (los insumos, la caja, la semana) se cuenta por tipo: si no, partiría de cero.
create function public.agent_today_streak_key_internal(p_key text, p_kind text)
returns text
language sql
immutable
set search_path to 'pg_catalog'
as $$
  select case
    when p_kind = 'stock_buy' then 'stock:buy:' || split_part(p_key, ':', 3)
    when p_kind in ('stock_short', 'stock_check', 'stock_count', 'cash_count', 'week_review', 'month_review', 'tasks_old',
                    'price_review', 'questions') then p_kind
    else p_key end
$$;

create function public.agent_today_shown_internal(p_tenant_id uuid, p_day date, p_now timestamptz)
returns jsonb
language sql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $$
  with open as materialized (
    select distinct p.open_day as day from public.workshop_open_periods_internal(p_tenant_id, p_day - 21, p_day - 1) p
  ), seen as (
    select public.agent_today_streak_key_internal(i.item_key, i.kind) as k, i.day, i.outcome
      from public.agent_today_items i
      join open on open.day = i.day
     where i.tenant_id = p_tenant_id and i.day between p_day - 21 and p_day - 1
  ), touched as (
    -- Usar su botón, dejarla para después o haberla hecho otra vez parte la cuenta de nuevo.
    select t.k, max(t.day) as day
      from (select public.agent_today_streak_key_internal(m.item_key, m.kind) as k, public.tenant_business_date(p_tenant_id, m.created_at) as day
              from public.agent_today_marks m
             where m.tenant_id = p_tenant_id and m.created_at > p_now - interval '21 days' and m.decision in ('acted', 'later', 'back')
            union all
            select seen.k, seen.day from seen where seen.outcome in ('done', 'dismissed')) t
     group by t.k
  )
  select coalesce(jsonb_object_agg(c.k, c.days), '{}'::jsonb)
    from (select seen.k, count(distinct seen.day) as days
            from seen left join touched on touched.k = seen.k
           where touched.day is null or seen.day > touched.day
           group by seen.k) c
$$;

-- 4. El peso y sus razones ------------------------------------------------------------------------------------

-- Una razón es {c: código, p: puntos, y lo que la muestra: at (hora), on (día), n (número)}. El peso es la suma,
-- corregida por lo gastada que está. p_ctx: day, zone, typical (una visita típica del taller) y shown (días).
create function public.agent_today_points_internal(
  p_key text, p_kind text, p_group text, p_rank numeric, p_data jsonb, p_now timestamptz, p_ctx jsonb)
returns jsonb
language plpgsql
stable
set search_path to 'pg_catalog', 'public'
as $$
declare
  v_zone text := p_ctx->>'zone';
  v_day date := (p_ctx->>'day')::date;
  v_why jsonb := '[]'::jsonb;
  v_said text := p_data#>>'{said,step}';
  v_since timestamptz := (p_data#>>'{job,since}')::timestamptz;
  v_stage text := p_data#>>'{job,stage}';
  v_step text := p_data#>>'{job,step}';
  v_total numeric := coalesce((p_data#>>'{job,total}')::numeric, 0);
  v_typical numeric := coalesce((p_ctx->>'typical')::numeric, 28000);
  v_money numeric := 0;
  v_days numeric := 0;
  v_level numeric := 1;
  v_at timestamptz;
  v_hours numeric;
  v_need interval;
  v_slack numeric;
  v_blocks integer := 0;
  v_shown integer := coalesce((p_ctx->'shown'->>public.agent_today_streak_key_internal(p_key, p_kind))::integer, 0);
  -- Alguien la espera, o es una obligación: no se gasta con los días. `unsure`: puede que ya esté hecha.
  v_owed boolean := true;
  v_unsure boolean := false;
  v_factor numeric := 1;
  v_sum numeric;
begin
  if v_since is not null then
    v_days := greatest(0, extract(epoch from p_now - v_since) / 86400);
  end if;

  if v_said = 'adjust_quote' then
    v_why := v_why || jsonb_build_object('c', 'hesitates', 'p', 42, 'at', p_data#>>'{said,at}');
    v_money := v_total;
  elsif v_said is not null then
    v_why := v_why || jsonb_build_object('c', 'said', 'p', 38, 'at', p_data#>>'{said,at}');
    v_money := coalesce((p_data#>>'{job,balance}')::numeric, 0);
  elsif p_kind in ('job_reply', 'chat_reply') then
    v_at := (p_data#>>'{chat,at}')::timestamptz;
    v_level := public.agent_today_asks_internal(p_data#>>'{chat,text}');
    v_hours := greatest(0, extract(epoch from p_now - v_at) / 3600);
    v_owed := false;
    -- «¿Están abiertos hoy?» de ayer ya no sirve contestarla.
    if v_level = 1 and (v_at at time zone v_zone)::date < v_day
       and public.mail_fold_internal(p_data#>>'{chat,text}') ~ '\m(h?abren|abiertos?|abrieron|atienden|horario|que hora|hoy)\M'
       and public.mail_fold_internal(p_data#>>'{chat,text}') !~ '\m(lista|listo|precio|cuanto|cuesta|presupuesto)\M' then
      v_level := 0;
      v_why := v_why || jsonb_build_object('c', 'expired', 'p', 0, 'at', v_at);
    end if;
    if v_level > 0 then
      v_why := v_why || jsonb_build_object('c', 'waits', 'p', round((35 + least(20, 2 * v_hours)) * v_level, 1), 'at', v_at);
      if (p_data#>>'{chat,promised}')::boolean then
        v_why := v_why || jsonb_build_object('c', 'promised', 'p', round(10 * v_level, 1));
      end if;
      if p_data ? 'job' then
        v_why := v_why || jsonb_build_object('c', 'inside', 'p', round(8 * v_level, 1), 'at', v_since);
      end if;
      v_money := case when v_level = 1 then greatest(v_total, v_typical) else 0 end;
    end if;
    -- Pasados tres días, contestar ya no es lo mismo.
    if v_hours > 72 then v_factor := 0.4; end if;
  elsif p_kind = 'not_delivered' then
    v_why := v_why || jsonb_build_object('c', 'undelivered', 'p', 42, 'at', p_data#>>'{delivery,at}');
  elsif p_kind = 'job_lines' then
    v_why := v_why || jsonb_build_object('c', 'agreed', 'p', 36, 'at', p_data#>>'{ask,at}');
    v_money := v_total;
  elsif p_kind = 'job_quote' then
    v_why := v_why || jsonb_build_object('c', 'inside', 'p',
      round(26 + case when v_step in ('send_quote', 'resend_quote') then 6 else 0 end + least(16, 8 * v_days), 1), 'at', v_since);
    v_money := v_total;
  elsif p_kind = 'job_diagnose' then
    v_why := v_why || jsonb_build_object('c', 'inside', 'p', round(22 + least(16, 8 * v_days), 1), 'at', v_since);
    v_money := v_typical;
  elsif p_kind = 'job_workshop' then
    v_why := v_why || jsonb_build_object('c', 'inside', 'p', round(20 + least(16, 4 * v_days), 1), 'at', v_since);
    if v_step = 'part_arrived' then
      v_why := v_why || jsonb_build_object('c', 'arrived', 'p', 8);
    elsif v_step = 'finish' then
      v_why := v_why || jsonb_build_object('c', 'started', 'p', 4);
    end if;
    v_money := v_total;
  elsif p_kind in ('job_pickup', 'job_unclaimed') then
    v_why := v_why || jsonb_build_object('c', 'ready', 'p', 8, 'at', v_since);
    v_money := coalesce((p_data#>>'{job,balance}')::numeric, 0);
    v_owed := false;
  elsif p_kind = 'job_no_answer' then
    v_why := v_why || jsonb_build_object('c', 'no_answer', 'p', 20, 'at', v_since);
    v_money := v_total;
    v_owed := false;
  elsif p_kind = 'job_open_quote' then
    v_why := v_why || jsonb_build_object('c', 'inside', 'p', 16, 'at', v_since);
  elsif p_kind = 'job_paused' then
    v_why := v_why || jsonb_build_object('c', 'paused', 'p', 8, 'at', v_since);
    v_owed := false;
  elsif p_kind = 'ask' and p_data ? 'loose' then
    v_why := v_why || jsonb_build_object('c', 'inside', 'p', 22, 'at', p_data#>>'{loose,left_at}');
    v_money := coalesce((p_data#>>'{loose,total}')::numeric, 0);
  elsif p_kind = 'ask' and p_group = 'first' then
    v_why := v_why || jsonb_build_object('c', 'claim', 'p', 50, 'at', p_data#>>'{ask,at}');
  elsif p_kind = 'ask' then
    v_why := v_why || jsonb_build_object('c', 'read', 'p', 18, 'at', p_data#>>'{ask,at}');
    v_owed := false;
  elsif p_kind in ('web_prepare', 'web_receipt') then
    v_why := v_why || jsonb_build_object('c', 'paid', 'p', 45, 'at', coalesce(p_data#>>'{web,paid_at}', p_data#>>'{web,since}'));
    v_money := coalesce((p_data#>>'{web,total}')::numeric, 0);
  elsif p_kind = 'web_stock' then
    v_why := v_why || jsonb_build_object('c', 'waits', 'p', 45, 'at', p_data#>>'{web,since}');
    v_money := coalesce((p_data#>>'{web,total}')::numeric, 0);
  elsif p_kind = 'web_quote' then
    v_at := (p_data#>>'{web,paid_at}')::timestamptz;
    v_hours := greatest(0, extract(epoch from p_now - v_at) / 3600);
    v_why := v_why || jsonb_build_object('c', 'waits', 'p', round(30 + least(15, v_hours / 2), 1), 'at', v_at);
    v_money := v_typical;
    v_owed := false;
  elsif p_kind = 'web_transfer' then
    -- Le toca al cliente.
    v_why := v_why || jsonb_build_object('c', 'their_turn', 'p', 8, 'at', p_data#>>'{web,since}');
    v_owed := false;
  elsif p_kind in ('part_buy', 'part_which') then
    v_why := v_why || jsonb_build_object('c', 'missing', 'p', 22, 'at', coalesce(p_data#>>'{part,since}', v_since::text));
    v_blocks := 1;
  elsif p_kind = 'order_enter' then
    v_at := (p_data#>>'{order,arrived_at}')::timestamptz;
    v_why := v_why || jsonb_build_object('c', 'arrived', 'p', 14 + case when v_at > p_now - interval '3 days' then 8 else 0 end, 'at', v_at);
    v_blocks := jsonb_array_length(coalesce(p_data#>'{order,waiting}', '[]'::jsonb));
    v_unsure := true;
  elsif p_kind = 'order_coming' then
    if (p_data#>>'{order,late_days}')::integer > 0 then
      v_why := v_why || jsonb_build_object('c', 'late', 'p', 26, 'on', p_data#>>'{order,on}');
    end if;
    v_blocks := jsonb_array_length(coalesce(p_data#>'{order,waiting}', '[]'::jsonb));
  elsif p_kind = 'order_pay' then
    v_why := v_why || jsonb_build_object('c', 'waits', 'p', 45, 'at', coalesce(p_data#>>'{chat,at}', p_data#>>'{order,ordered_at}'));
    v_blocks := jsonb_array_length(coalesce(p_data#>'{order,waiting}', '[]'::jsonb));
  elsif p_kind = 'stock_buy' then
    v_why := v_why || jsonb_build_object('c', 'turn', 'p', 14, 'n', (p_data->>'count')::integer);
    if (p_data#>>'{turn,gone}')::integer > 0 then
      v_why := v_why || jsonb_build_object('c', 'gone', 'p', least(12, 4 * (p_data#>>'{turn,gone}')::integer), 'n', (p_data#>>'{turn,gone}')::integer);
    end if;
    v_blocks := coalesce((p_data#>>'{turn,jobs}')::integer, 0);
  elsif p_kind = 'bill_due' then
    v_why := v_why || jsonb_build_object('c', 'due', 'on', p_data#>>'{bill,on}', 'p', case
      -- Un sueldo es de una persona. El IVA cobra multa desde el día siguiente. Lo demás espera un día sin costo.
      when p_data#>>'{bill,kind}' = 'wages' then case when (p_data#>>'{bill,on}')::date <= v_day then 45 else 25 end
      when p_data#>>'{bill,kind}' = 'vat' then case when (p_data#>>'{bill,on}')::date between v_day and v_day + 1 then 45
                                                    when (p_data#>>'{bill,on}')::date < v_day then 30 else 18 end
      when (p_data#>>'{bill,on}')::date <= v_day + 1 then 26 else 16 end);
    v_unsure := true;
  elsif p_kind = 'bill_unclear' then
    v_why := v_why || jsonb_build_object('c', 'due', 'on', p_data#>>'{bill,on}', 'p', 16);
    v_unsure := true;
  elsif p_kind = 'freight_pay' then
    v_why := v_why || jsonb_build_object('c', 'unrecorded', 'p', 24, 'at', p_data#>>'{freight,at}');
  elsif p_kind = 'task' then
    v_why := v_why || jsonb_build_object('c', 'task', 'p', case when p_rank <= 5 then 40 when p_rank <= 15 then 28 else 14 end);
    v_owed := p_rank <= 15;
    if (p_data#>>'{task,mine}')::boolean then
      v_why := v_why || jsonb_build_object('c', 'mine', 'p', 6);
    end if;
    v_at := (p_data#>>'{task,due}')::timestamptz;
    if (v_at at time zone v_zone)::date = v_day then
      v_why := v_why || jsonb_build_object('c', 'due', 'at', v_at, 'p', case when v_at < p_now + interval '70 minutes' then 24 else 14 end);
    elsif v_at < p_now and v_at > p_now - interval '4 days' then
      v_why := v_why || jsonb_build_object('c', 'due', 'at', v_at, 'p', 10);
    end if;
    -- Parece hecha: falta un toque, no trabajo.
    if p_data#>'{task,seen}' is not null then v_unsure := true; end if;
  elsif p_kind = 'cash_count' then
    v_why := v_why || jsonb_build_object('c', 'routine', 'p', case when p_group = 'first' then 30 else 12 end, 'n', (p_data#>>'{cash,days}')::integer);
    v_owed := false;
  elsif p_kind = 'price_review' then
    v_why := v_why || jsonb_build_object('c', 'gain', 'p', 16, 'n', (p_data->>'gain')::numeric);
    v_owed := false;
  elsif p_kind in ('visit', 'web_pickup') then
    v_why := v_why || jsonb_build_object('c', 'comes', 'p', 6, 'at', coalesce(p_data#>>'{visit,from}', p_data#>>'{web,ready_at}'));
  else
    v_why := v_why || jsonb_build_object('c', 'routine', 'p', case p_kind
      when 'stock_count' then 12 when 'bank_unread' then 16 when 'bank_question' then 14 when 'stock_check' then 8 when 'app_behind' then 8
      when 'bank_commission' then 8 when 'week_review' then 5 when 'month_review' then 5 when 'tasks_old' then 5 when 'source_down' then 2 else 4 end);
    v_owed := false;
  end if;

  -- Un compromiso con hora: lo que falta de trabajo se descuenta del tiempo que queda. Con la bici lista no hay
  -- nada que apurar.
  if left(p_kind, 4) = 'job_' and coalesce(v_stage, '') in ('recepcion', 'taller', 'con_cliente') then
    v_at := case when p_data#>>'{visit,purpose}' is distinct from 'dropoff'
                  and ((p_data#>>'{visit,from}')::timestamptz at time zone v_zone)::date = v_day then (p_data#>>'{visit,from}')::timestamptz end;
    if v_at is null and ((p_data#>>'{job,deadline}')::timestamptz at time zone v_zone)::date <= v_day then
      v_at := (p_data#>>'{job,deadline}')::timestamptz;
    end if;
    if v_at is not null then
      v_need := case when v_step = 'finish' then interval '45 minutes' when v_stage = 'taller' then interval '90 minutes' else interval '110 minutes' end;
      v_slack := extract(epoch from v_at - v_need - p_now) / 60;
      v_why := v_why || jsonb_build_object('c', case when v_slack <= 0 then 'late' else 'clock' end, 'at', v_at,
        'p', case when v_slack <= 0 then 60 when v_slack <= 60 then 50 when v_slack <= 180 then 38 else 24 end);
    end if;
  end if;

  if v_blocks > 0 then
    v_why := v_why || jsonb_build_object('c', 'blocks', 'p', least(36, 12 * v_blocks), 'n', v_blocks);
  end if;
  if v_money > 1000 then
    v_why := v_why || jsonb_build_object('c', 'money', 'p', round(least(12, 5.7 * log(v_money / 1000)), 1), 'n', round(v_money));
  end if;

  -- Desde el tercer día a la vista casi nadie la toca. Lo que alguien espera no baja por eso; lo que puede estar
  -- hecho, un poco: ahí lo que falta es preguntarlo.
  if v_shown >= 3 then
    v_factor := v_factor * case when not v_owed then greatest(0.25, power(0.75, v_shown - 2)) when v_unsure then 0.8 else 1 end;
    v_why := v_why || jsonb_build_object('c', 'untouched', 'p', 0, 'n', v_shown);
  end if;

  select coalesce(sum((r.value->>'p')::numeric), 0) into v_sum from jsonb_array_elements(v_why) r;
  return jsonb_build_object('score', round(least(100, greatest(0, v_sum * v_factor)))::integer, 'why', coalesce((
    -- Lo que más pesó, hasta tres. «Nadie la ha tocado» va al final, si cabe.
    select jsonb_agg(jsonb_strip_nulls(top.value - 'p') order by (top.value->>'p')::numeric desc, top.n)
      from (select r.value, r.n from jsonb_array_elements(v_why) with ordinality r(value, n)
             order by (r.value->>'p')::numeric desc, r.n limit 3) top), '[]'::jsonb));
end;
$$;

-- 5. El peso de cada fila para quien mira, el lugar que tuvo y el que habría tenido ---------------------------

create function public.agent_today_weights_internal(p_tenant_id uuid, p_actor uuid, p_now timestamptz, p_rows jsonb)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $$
declare
  v_owner uuid := public.agent_today_owner_internal(p_tenant_id);
  v_day date := public.tenant_business_date(p_tenant_id, p_now);
  v_ctx jsonb;
  v_people uuid[];
  v_rows jsonb;
begin
  v_ctx := jsonb_build_object('day', v_day, 'zone', public.workshop_time_zone_internal(p_tenant_id),
    'shown', public.agent_today_shown_internal(p_tenant_id, v_day, p_now),
    -- Lo que deja una visita típica: con eso se compara lo que todavía no tiene precio.
    'typical', (select round(percentile_cont(0.5) within group (order by job.total_cost)::numeric)
                  from public.mechanic_jobs job
                 where job.tenant_id = p_tenant_id and job.deleted_at is null and job.total_cost > 0
                   and job.delivered_at between p_now - interval '120 days' and p_now));
  v_people := array(
    select distinct profile.user_id
      from public.attendances shift
      join public.user_profiles profile on profile.employee_id = shift.employee_id and profile.tenant_id = p_tenant_id and profile.is_active
     where shift.tenant_id = p_tenant_id and shift.check_out is null and shift.check_in between p_now - interval '14 hours' and p_now);

  with listed as (
    select n.*, row_number() over (
             order by case n.grp when 'first' then 1 when 'pickup' then 2 when 'workshop' then 3 when 'calm' then 4 else 5 end,
                      n.rank, n.sort_at nulls last, (n.data#>>'{chat,at}')::timestamptz desc nulls last, n.item_key) as old_place
      from jsonb_to_recordset(p_rows) n(item_key text, kind text, grp text, audience text, rank numeric, sort_at timestamptz,
                                        data jsonb, later_until timestamptz)
     where (n.later_until is null or n.later_until <= p_now)
       and (n.audience = 'shop' or v_owner = p_actor or (v_owner is null and (select public.can_manage_tenant_accounting(p_tenant_id))))
       and public.agent_today_kind_reaches_me_internal(p_tenant_id, n.kind)
  ), weighed as materialized (
    select listed.*, public.agent_today_points_internal(listed.item_key, listed.kind, listed.grp, listed.rank, listed.data, p_now, v_ctx) as w
      from listed
  ), mine as (
    -- Lo que sólo decide quien manda va primero en su lista; lo del taller le llega cuando de verdad apura.
    select weighed.*, case when v_owner is distinct from p_actor then (weighed.w->>'score')::numeric
                           when weighed.audience = 'owner' then least(100, (weighed.w->>'score')::numeric + 8)
                           else (weighed.w->>'score')::numeric * 0.8 end as score
      from weighed
  ), placed as (
    select mine.*, row_number() over (order by mine.score desc, mine.old_place) as new_place from mine
  )
  select jsonb_agg(jsonb_build_object('key', placed.item_key, 'kind', placed.kind, 'group', placed.grp, 'old', placed.old_place, 'new', placed.new_place,
           'weight', jsonb_build_object('score', round(placed.score)::integer, 'why', placed.w->'why')) order by placed.old_place)
    into v_rows
    from placed;
  return jsonb_build_object('people', to_jsonb(v_people), 'rows', coalesce(v_rows, '[]'::jsonb));
end;
$$;

-- Una por persona y media hora. De paso se van las de hace más de cuatro meses.
create function public.agent_today_photo_internal(p_tenant_id uuid, p_actor uuid, p_now timestamptz, p_weights jsonb)
returns void
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $$
declare
  v_slot timestamptz := date_bin('30 minutes', p_now, timestamptz '2026-01-01 00:00:00+00');
begin
  if jsonb_array_length(p_weights->'rows') = 0
     or exists (select 1 from public.agent_today_photos photo
                 where photo.tenant_id = p_tenant_id and photo.viewer = p_actor and photo.slot = v_slot) then
    return;
  end if;
  insert into public.agent_today_photos (tenant_id, viewer, slot, taken_at, day, people, rows)
  select p_tenant_id, p_actor, v_slot, p_now, public.tenant_business_date(p_tenant_id, p_now),
         array(select jsonb_array_elements_text(p_weights->'people')::uuid),
         (select jsonb_agg(jsonb_build_object('k', r.value->'key', 't', r.value->'kind', 'g', r.value->'group', 'o', r.value->'old', 'n', r.value->'new',
                   'w', r.value#>'{weight,score}', 'y', (select coalesce(jsonb_agg(y.value->'c'), '[]'::jsonb) from jsonb_array_elements(r.value#>'{weight,why}') y))
                   order by (r.value->>'old')::integer)
            from jsonb_array_elements(p_weights->'rows') r)
  on conflict do nothing;
  delete from public.agent_today_photos photo
   where photo.tenant_id = p_tenant_id and photo.day < public.tenant_business_date(p_tenant_id, p_now) - 120;
end;
$$;

-- 6. El examen: de las cinco primeras, cuántas se hicieron después ese día ------------------------------------

-- Hacerse no es lo mismo que importar: lo que sale arriba se hace más por estar arriba. Por eso va al lado cuántas
-- esperas largas (alguien esperando cuatro horas o más) estaban entre las cinco primeras con cada orden.
create function public.agent_today_exam_internal(p_tenant_id uuid, p_from date, p_to date)
returns table (day date, viewer uuid, photos bigint, old_done numeric, new_done numeric, best_possible numeric,
               long_waits bigint, old_saw bigint, new_saw bigint)
language sql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $$
  with rows as materialized (
    select photo.day, photo.viewer, photo.slot, r.value->>'k' as item_key, (r.value->>'o')::integer as o, (r.value->>'n')::integer as n,
           r.value->'y' ? 'waits' as waits,
           coalesce(item.outcome = 'done' and item.gone_at > photo.taken_at, false) as done
      from public.agent_today_photos photo
      cross join lateral jsonb_array_elements(photo.rows) r
      left join public.agent_today_items item on item.tenant_id = photo.tenant_id and item.day = photo.day and item.item_key = r.value->>'k'
     where photo.tenant_id = p_tenant_id and photo.day between p_from and p_to
  ), moments as (
    select rows.day, rows.viewer, rows.slot, least(5, count(*)) as size,
           count(*) filter (where rows.o <= 5 and rows.done) as old_done, count(*) filter (where rows.n <= 5 and rows.done) as new_done,
           least(5, count(*) filter (where rows.done)) as best
      from rows group by 1, 2, 3
  ), waits as (
    select rows.day, rows.viewer, rows.item_key, min(rows.o) as o, min(rows.n) as n
      from rows where rows.waits
     group by 1, 2, 3 having max(rows.slot) - min(rows.slot) >= interval '4 hours'
  )
  select m.day, m.viewer, count(*), round(100.0 * sum(m.old_done) / nullif(sum(m.size), 0)), round(100.0 * sum(m.new_done) / nullif(sum(m.size), 0)),
         round(100.0 * sum(m.best) / nullif(sum(m.size), 0)),
         (select count(*) from waits w where w.day = m.day and w.viewer = m.viewer),
         (select count(*) from waits w where w.day = m.day and w.viewer = m.viewer and w.o <= 5),
         (select count(*) from waits w where w.day = m.day and w.viewer = m.viewer and w.n <= 5)
    from moments m group by m.day, m.viewer order by m.day, m.viewer
$$;

-- 7. La lectura de siempre lleva el peso y deja la foto -------------------------------------------------------

select pg_temp.patch_function('public.agent_today_v1()', jsonb_build_array(
  jsonb_build_array($a$  v_rows jsonb;
  v_result jsonb;$a$, $b$  v_rows jsonb;
  v_weights jsonb;
  v_weight_of jsonb := '{}'::jsonb;
  v_result jsonb;$b$),
  jsonb_build_array($a$  select jsonb_build_object(
    'day', v_day,$a$, $b$  -- Cuánto pesa cada cosa y por qué (20261231000000). Si algo falla aquí, la lista sale igual.
  if public.agent_today_weight_mode_internal(v_tenant) <> 'off' then
    begin
      v_weights := public.agent_today_weights_internal(v_tenant, v_actor, v_now, v_rows);
      select coalesce(jsonb_object_agg(r.value->>'key', r.value->'weight'), '{}'::jsonb) into v_weight_of
        from jsonb_array_elements(v_weights->'rows') r;
      perform public.agent_today_photo_internal(v_tenant, v_actor, v_now, v_weights);
    exception when others then
      raise warning 'agent_today_weights: % %', sqlstate, sqlerrm;
      v_weight_of := '{}'::jsonb;
    end;
  end if;

  select jsonb_build_object(
    'day', v_day,$b$),
  jsonb_build_array($a$                       || n.data order by$a$, $b$                       || n.data
                       || case when v_weight_of ? n.item_key then jsonb_build_object('weight', v_weight_of->n.item_key) else '{}'::jsonb end order by$b$)));

revoke all on function public.agent_today_weight_mode_internal(uuid) from public, anon, authenticated, service_role;
revoke all on function public.agent_today_asks_internal(text) from public, anon, authenticated, service_role;
revoke all on function public.agent_today_streak_key_internal(text, text) from public, anon, authenticated, service_role;
revoke all on function public.agent_today_shown_internal(uuid, date, timestamptz) from public, anon, authenticated, service_role;
revoke all on function public.agent_today_points_internal(text, text, text, numeric, jsonb, timestamptz, jsonb) from public, anon, authenticated, service_role;
revoke all on function public.agent_today_weights_internal(uuid, uuid, timestamptz, jsonb) from public, anon, authenticated, service_role;
revoke all on function public.agent_today_photo_internal(uuid, uuid, timestamptz, jsonb) from public, anon, authenticated, service_role;
revoke all on function public.agent_today_exam_internal(uuid, date, date) from public, anon, authenticated, service_role;

commit;
