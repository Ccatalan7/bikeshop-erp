-- Read-back for 20261224061000. Before the migration the first check fails.
select 1 / (position('agent_today_chats_internal' in pg_get_functiondef(
  'public.assistant_search_conversations_v1(text,text,text,text,boolean,boolean,integer,integer)'::regprocedure)) > 0)::integer
  as the_assistant_asks_the_rule_of_today;

select 1 / (position('(select public.user_tenant_id())' in
  pg_get_functiondef('public.job_for_staff_internal(uuid)'::regprocedure)) > 0)::integer as the_shop_is_asked_once;
