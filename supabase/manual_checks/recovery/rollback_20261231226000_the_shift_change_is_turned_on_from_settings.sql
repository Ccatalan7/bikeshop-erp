begin;
create or replace function public.shift_session_on_internal(p_tenant uuid)
returns boolean language sql stable security definer set search_path to 'pg_catalog', 'public', 'pg_temp' as $$
  select exists (select from public.company_settings s
                  where s.tenant_id = p_tenant and s.key = 'shift_session_mode' and lower(btrim(s.value)) = 'on')
$$;
create or replace function public.shop_sign_in_ring_internal(p_tenant uuid, p_id uuid)
returns void language plpgsql security definer set search_path to 'pg_catalog', 'public', 'pg_temp' as $$
declare
  host text := public.bike_portrait_host_internal();
  secret text;
begin
  select s.decrypted_secret into secret from vault.decrypted_secrets s
   where s.name = 'push_notification_webhook_secret' and nullif(s.decrypted_secret, '') is not null
   order by s.created_at desc limit 1;
  if secret is null or host is null then
    return;
  end if;
  perform net.http_post(
    url := host || '/functions/v1/push-notification',
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-push-webhook-secret', secret),
    body := jsonb_build_object('type', 'SHOP_SIGN_IN', 'table', 'shop_sign_ins', 'schema', 'public',
                               'record', jsonb_build_object('id', p_id, 'tenant_id', p_tenant)),
    timeout_milliseconds := 5000);
exception when others then
  raise warning 'shop sign in ring: %', sqlstate;
end
$$;
create or replace function public.shop_account_notice_internal(p_tenant uuid, p_user uuid, p_type text, p_title text, p_body text)
returns void language plpgsql security definer set search_path to 'pg_catalog', 'public', 'pg_temp' as $$
declare
  notice uuid;
begin
  insert into public.erp_notifications (tenant_id, type, title, body, route, entity_type, entity_id, severity, recipient_user_id, occurred_at)
  values (p_tenant, p_type, p_title, p_body, '/settings/profile', 'shop_computer', gen_random_uuid(), 'info', p_user, clock_timestamp())
  returning id into notice;
  if notice is not null then
    perform public.ring_erp_notice_internal(p_tenant, notice);
  end if;
exception when others then
  raise warning 'shop account notice: %', sqlstate;
end
$$;
create or replace function public.shop_computers_v1()
returns jsonb language plpgsql stable security definer set search_path to 'pg_catalog', 'public', 'pg_temp' as $$
declare
  shop uuid := public.erp_member_tenant_id();
  boss boolean;
begin
  if shop is null or auth.uid() is null then
    raise exception 'shop_computer_forbidden' using errcode = '42501';
  end if;
  if not public.shift_session_on_internal(shop) then
    return jsonb_build_object('mode', 'off');
  end if;
  boss := public.can_manage_tenant_users(shop);
  return jsonb_build_object('mode', 'on', 'manages', boss,
    'computers', case when boss then (
      select coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object('id', c.id, 'key', c.computer_key, 'name', c.name, 'since', c.user_since,
               'person', case when c.closed_at is null then public.shop_first_name_internal(shop, c.user_id) end)) order by c.added_at), '[]'::jsonb)
        from public.shop_computers c where c.tenant_id = shop and c.ended_at is null) else '[]'::jsonb end,
    'phones', (
      select coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object('id', k.id, 'person', public.shop_first_name_internal(shop, k.user_id), 'mine', k.user_id = auth.uid(),
               'kind', k.kind, 'credential_id', case when k.user_id = auth.uid() then k.credential_id end,
               'phone', k.phone_name, 'added_at', k.added_at, 'used_at', k.used_at)) order by k.user_id <> auth.uid(), k.added_at), '[]'::jsonb)
        from public.person_phone_keys k where k.tenant_id = shop and k.removed_at is null and (boss or k.user_id = auth.uid())));
end
$$;
create or replace function public.shop_sign_in_answer_v1(
  p_id uuid, p_user uuid, p_number integer, p_key uuid, p_sign_count bigint default null, p_new_key jsonb default null, p_fresh boolean default false)
returns text language plpgsql security definer set search_path to 'pg_catalog', 'public', 'pg_temp' as $$
declare
  asked public.shop_sign_ins%rowtype;
  used uuid;
  why text;
begin
  perform public.shop_sign_in_service_only_internal();
  select * into asked from public.shop_sign_ins s where s.id = p_id and s.user_id = p_user for update;
  if asked.id is null or asked.state <> 'asked' or asked.expires_at <= clock_timestamp()
     or not public.shift_session_on_internal(asked.tenant_id) or not public.shop_account_works_internal(asked.tenant_id, p_user) then
    return 'expired';
  end if;
  why := case when p_key is null and p_new_key is null then 'proof' when p_number is distinct from asked.number::integer then 'number' end;
  if why is not null then
    update public.shop_sign_ins s set state = 'refused', refused_why = why, moved_at = clock_timestamp() where s.id = asked.id;
    insert into public.shop_computer_events (tenant_id, computer_id, what, user_id, by_user, sign_in_id)
    values (asked.tenant_id, asked.computer_id, 'refused', asked.user_id, asked.asked_by, asked.id);
    return why;
  end if;
  if p_key is not null then
    update public.person_phone_keys k set used_at = clock_timestamp(), sign_count = greatest(k.sign_count, coalesce(p_sign_count, 0))
     where k.id = p_key and k.tenant_id = asked.tenant_id and k.user_id = p_user and k.removed_at is null returning k.id into used;
  else
    perform pg_advisory_xact_lock(hashtextextended('person_phone_key:' || p_user::text, 0));
    if coalesce(p_fresh, false)
       or not exists (select from public.person_phone_keys k where k.tenant_id = asked.tenant_id and k.user_id = p_user and k.removed_at is null) then
      -- Su dueña se entera de cada uno, también del primero: pudo activarlo otra persona con una sesión que quedó abierta.
      perform public.shop_account_notice_internal(asked.tenant_id, p_user, 'shop_phone_key_added',
        case when exists (select from public.person_phone_keys k where k.tenant_id = asked.tenant_id and k.user_id = p_user)
             then 'Otro teléfono puede entrar con tu cuenta' else 'Tu teléfono quedó listo para entrar' end,
        coalesce(left(nullif(btrim(p_new_key ->> 'phone'), ''), 60), 'Teléfono'));
      insert into public.person_phone_keys (tenant_id, user_id, kind, credential_id, public_key, sign_count, phone_name, used_at)
      values (asked.tenant_id, p_user, p_new_key ->> 'kind', p_new_key ->> 'credential_id', decode(p_new_key ->> 'public_key', 'base64'),
              greatest(coalesce((p_new_key ->> 'sign_count')::bigint, 0), 0), left(nullif(btrim(p_new_key ->> 'phone'), ''), 60), clock_timestamp())
      returning id into used;
    end if;
  end if;
  if used is null then
    return 'no_key';
  end if;
  update public.shop_sign_ins s set state = 'approved', key_id = used, moved_at = clock_timestamp() where s.id = asked.id;
  return 'approved';
end
$$;
create or replace function public.shop_sign_in_claim_v1(p_key uuid, p_secret text, p_id uuid, p_claim text)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'public', 'auth', 'pg_temp' as $$
declare
  asked public.shop_sign_ins%rowtype;
begin
  perform public.shop_sign_in_service_only_internal();
  update public.shop_sign_ins s set state = 'used', moved_at = clock_timestamp()
    from public.shop_computers c
   where s.id = p_id and s.kind = 'enter' and s.state = 'approved' and s.moved_at > clock_timestamp() - interval '60 seconds'
     and s.claim_hash = sha256(convert_to(p_claim, 'utf8'))
     and c.id = s.computer_id and c.computer_key = p_key and c.ended_at is null and c.secret_hash = sha256(convert_to(p_secret, 'utf8'))
     and public.shift_session_on_internal(s.tenant_id) and public.shop_account_works_internal(s.tenant_id, s.user_id)
  returning s.* into asked;
  if asked.id is null then
    return null;
  end if;
  return (select jsonb_build_object('user_id', account.id, 'email', account.email) from auth.users account where account.id = asked.user_id);
end
$$;
drop function if exists public.shift_session_set_mode_v1(text);
drop function if exists public.shift_session_for_internal(uuid, uuid);
drop function if exists public.shift_session_started_internal(uuid);
notify pgrst, 'reload schema';
commit;
