-- El asistente cuenta de «Hoy» lo mismo que muestra «Hoy».
--
-- 20261226180000 dejó en «Hoy» sólo lo que cada cuenta puede hacer: comprar y confirmar una
-- transferencia, a quien tiene acceso contable; contar la caja y pagar un flete, también a quien cobra.
-- La lista que lee el asistente sale de las mismas filas por otra función y seguía nombrándolas. Ahora
-- las dos preguntan en un solo lugar.
--
-- Vuelta atrás: volver a crear assistant_list_today_v1 y agent_today_v1 desde sus migraciones.
begin;
set local lock_timeout = '5s';

create function public.agent_today_kind_reaches_me_internal(p_tenant uuid, p_kind text)
returns boolean language sql stable security definer set search_path = '' as $$
  select p_kind not in ('stock_buy', 'web_transfer', 'cash_count', 'freight_pay')
      or public.can_manage_tenant_accounting(p_tenant)
      or (p_kind in ('cash_count', 'freight_pay')
          and p_tenant = any (public.rls_permitted_tenant_ids(array['cashier'], 'access_pos')))
$$;
comment on function public.agent_today_kind_reaches_me_internal(uuid, text) is
  'Si quien pregunta puede hacer eso de «Hoy». La usan la pestaña y el asistente (20261226230000).';
revoke all on function public.agent_today_kind_reaches_me_internal(uuid, text) from public, anon, authenticated, service_role;

do $patch$
declare
  v_today text := pg_get_functiondef('public.agent_today_v1()'::regprocedure);
  v_said text := pg_get_functiondef('public.assistant_list_today_v1(integer)'::regprocedure);
  v_old constant text := '         and (n.kind not in (''stock_buy'', ''web_transfer'', ''cash_count'', ''freight_pay'')
              or (select public.can_manage_tenant_accounting(v_tenant))
              or (n.kind in (''cash_count'', ''freight_pay'')
                  and (select v_tenant = any (public.rls_permitted_tenant_ids(array[''cashier''], ''access_pos'')))))), ''[]''::jsonb),';
  v_line constant text := '       and n.kind <> ''source_down''';
begin
  if cardinality(string_to_array(v_today, v_old)) <> 2 or cardinality(string_to_array(v_said, v_line)) <> 2 then
    raise exception 'agent_today_v1 or assistant_list_today_v1 changed shape, review before patching';
  end if;
  execute replace(v_today, v_old, '         and public.agent_today_kind_reaches_me_internal(v_tenant, n.kind)), ''[]''::jsonb),');
  execute replace(v_said, v_line, v_line || '
       and public.agent_today_kind_reaches_me_internal(v_tenant, n.kind)');
end
$patch$;

commit;
