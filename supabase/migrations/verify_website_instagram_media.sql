-- Read-back for 20261201052300_website_instagram_media.sql.
-- Each denominator is catalog-derived: an absent change fails SQL.
select 1 / count(*)::integer as checks_table_is_closed
from pg_class c
where c.oid = 'public.meta_instagram_media_checks'::regclass
  and c.relrowsecurity
  and not has_table_privilege('anon', c.oid, 'select')
  and not has_table_privilege('anon', c.oid, 'insert')
  and not has_table_privilege('anon', c.oid, 'update')
  and not has_table_privilege('anon', c.oid, 'delete')
  and not has_table_privilege('anon', c.oid, 'truncate')
  and not has_table_privilege('anon', c.oid, 'references')
  and not has_table_privilege('anon', c.oid, 'trigger')
  and not has_table_privilege('authenticated', c.oid, 'select')
  and not has_table_privilege('authenticated', c.oid, 'insert')
  and not has_table_privilege('authenticated', c.oid, 'update')
  and not has_table_privilege('authenticated', c.oid, 'delete')
  and not has_table_privilege('authenticated', c.oid, 'truncate')
  and not has_table_privilege('authenticated', c.oid, 'references')
  and not has_table_privilege('authenticated', c.oid, 'trigger');

select 1 / count(*)::integer as state_is_service_only
from pg_proc
where oid = 'public.website_instagram_media_state_v1(uuid)'::regprocedure
  and prosecdef
  and has_function_privilege('service_role', oid, 'execute')
  and not has_function_privilege('anon', oid, 'execute')
  and not has_function_privilege('authenticated', oid, 'execute');

select 1 / count(*)::integer as record_is_service_only
from pg_proc
where oid = 'public.record_website_instagram_media_v1(uuid,jsonb,text[],text[],text)'::regprocedure
  and prosecdef
  and has_function_privilege('service_role', oid, 'execute')
  and not has_function_privilege('anon', oid, 'execute')
  and not has_function_privilege('authenticated', oid, 'execute')
  and pg_get_functiondef(oid) like '%instagram_media_v1%'
  and pg_get_functiondef(oid) like '%limit 60%';

select 1 / count(*)::integer as dispatch_sweeps_instagram_accounts
from pg_proc
where oid = 'public.dispatch_meta_channel_sweeps()'::regprocedure
  and prosecdef
  and has_function_privilege('service_role', oid, 'execute')
  and not has_function_privilege('authenticated', oid, 'execute')
  and pg_get_functiondef(oid) like '%meta_instagram_media_checks%'
  and pg_get_functiondef(oid) like '%meta_message_media_due(event)%'
  and pg_get_functiondef(oid) like '%meta_contact_profile_due(%';

-- The collage's key is public, like the reviews the store already shows.
select 1 / count(*)::integer as collage_key_is_not_sensitive
from (select 1) one
where not public.website_setting_is_sensitive('instagram_media_v1');

-- The shop's Instagram channel resolves to its tenant.
select 1 / count(*)::integer as shop_channel_is_an_instagram_account
from public.meta_channels channel
where channel.tenant_id = '5443b130-cc28-45af-a420-cd500b288890'::uuid
  and channel.provider = 'instagram'
  and channel.is_active;
