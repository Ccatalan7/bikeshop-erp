-- Verifica 20261226230000_the_assistant_lists_today_like_hoy.sql. Lo que falte falla con «division by zero».
select 1 / (count(*) = 2)::integer as both_ask_in_one_place
  from pg_proc routine where routine.pronamespace = 'public'::regnamespace
   and routine.proname in ('agent_today_v1', 'assistant_list_today_v1')
   and position('agent_today_kind_reaches_me_internal' in routine.prosrc) > 0
   and position('''stock_buy'', ''web_transfer''' in routine.prosrc) = 0;
