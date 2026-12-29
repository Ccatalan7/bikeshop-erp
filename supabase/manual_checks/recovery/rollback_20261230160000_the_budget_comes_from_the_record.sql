-- Vuelta atrás de 20261230160000: el presupuesto vuelve a salir del saldo proyectado.
-- Antes hay que volver atrás 20261230180000 y 20261230170000.
begin;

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

select pg_temp.patch_function('public.cash_ahead_internal(uuid, integer, timestamp with time zone)', jsonb_build_array(
  jsonb_build_array($a$  v_tight date;
  v_plan jsonb := public.purchase_month_internal(p_tenant_id, p_now);
begin$a$, $b$  v_tight date;
begin$b$),
  jsonb_build_array($a$    'budget', coalesce((v_plan->>'week')::bigint, greatest(floor(v_budget / 1000) * 1000, 0)::bigint),
    -- El presupuesto del mes, según el registro de compras (20261230160000).
    'month', case when v_plan ? 'budget' then v_plan end,$a$,
    $b$    'budget', greatest(floor(v_budget / 1000) * 1000, 0)::bigint,$b$)));

CREATE OR REPLACE FUNCTION public.purchase_budget_v1()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_tenant uuid := public.user_tenant_id();
  v_ahead jsonb;
  v_budget bigint;
  v_spare bigint;
begin
  if v_tenant is null or auth.uid() is null or not (v_tenant = any (public.rls_purchase_tenant_ids())) then
    raise exception using errcode = '42501', message = 'purchase_budget_forbidden';
  end if;
  v_ahead := public.cash_ahead_internal(v_tenant, 6, clock_timestamp());
  if public.can_manage_tenant_accounting(v_tenant) then
    return v_ahead;
  end if;
  v_budget := coalesce((v_ahead->>'budget')::bigint, 0);
  select min((week.item->>'balance')::bigint) - coalesce((v_ahead->>'cushion')::bigint, 0) into v_spare
    from jsonb_array_elements(v_ahead->'weeks') week(item);
  return jsonb_build_object(
    'only_budget', true,
    'today', v_ahead->'today',
    'budget', v_budget,
    'weeks', jsonb_build_array(jsonb_build_object(
      'from', v_ahead#>'{weeks,0,from}', 'to', v_ahead#>'{weeks,0,to}',
      'balance', greatest(least(coalesce(v_spare, 0), 3 * v_budget), 0))));
end;
$function$;

drop function public.purchase_month_internal(uuid, timestamptz);
drop function public.purchases_on_order_internal(uuid);

commit;
