-- El neumático se parece al que usa la bici, y cada dato dice de dónde salió.
--
-- Con sólo el diámetro, a una bici de cerro le «coincidía» un 700x25. En los 39 neumáticos puestos en un año, el nuevo
-- quedó siempre a menos de 10 mm del ancho que ya se esperaba: avisa y va al final, no impide. Si el ancho no se sabe,
-- no se pide: es una ayuda, no una medida que decida.
begin;
set local lock_timeout = '4s';

create function pg_temp.patch_function(p_function regprocedure, p_pairs jsonb) returns void language plpgsql as $$
declare
  v_source text := pg_get_functiondef(p_function);
  pair jsonb;
begin
  for pair in select value from jsonb_array_elements(p_pairs) loop
    if (length(v_source) - length(replace(v_source, pair ->> 0, ''))) / nullif(length(pair ->> 0), 0) is distinct from 1 then
      raise exception 'No está una sola vez en %: %', p_function, left(pair ->> 0, 120);
    end if;
    v_source := replace(v_source, pair ->> 0, pair ->> 1);
  end loop;
  execute v_source;
end $$;

alter table public.fit_unions add column if_known boolean not null default false;
comment on column public.fit_unions.if_known is 'Cuenta sólo cuando se saben los dos lados. Si falta uno, no se pide ni deja el calce pendiente.';
select pg_temp.patch_function('public.fit_by_union_internal(jsonb)'::regprocedure, jsonb_build_array(jsonb_build_array(
$old$    if side is null and u->>'on_side' is not null then$old$,
$new$    if said = 'missing' and u->>'if_known' = 'true' then continue; end if;
    if side is null and u->>'on_side' is not null then$new$)));
select pg_temp.patch_function('public.fit_brief_internal(text,jsonb,jsonb,jsonb,text)'::regprocedure, jsonb_build_array(jsonb_build_array(
$old$if h is null and u->>'optional' = 'true' then continue; end if;$old$,
$new$if h is null and (u->>'optional' = 'true' or u->>'if_known' = 'true') then continue; end if;$new$)));
-- El aro que dice la persona también da una idea del ancho: 29 es de cerro y 700C, de calle.
select pg_temp.patch_function('public.fit_told_internal(uuid,jsonb)'::regprocedure, jsonb_build_array(jsonb_build_array(
$old$    union all
    -- El mismo modelo en dos aros deja las dos medidas como posibles.$old$,
$new$    union all
    select s.side || 'TireWidthMm', 5, jsonb_build_object('v', w.v, 's', 'wheel_size', 'c', 'suggested', 'approximate', true)
      from sides s cross join (select public.fit_tire_widths_internal(p_told ->> 'wheel') as v) w where w.v is not null
    union all
    -- El mismo modelo en dos aros deja las dos medidas como posibles.$new$)));

insert into public.fit_unions (family, key, field, fact, compares, slack, weight, place, reads, says, solves, asks, sources, is_active, if_known)
values ('tire', 'neumatico-ancho', 'tire_width_mm', '{side}TireWidthMm', 'same', 10, 'warns', 4, '{}',
  'El ancho del neumático se parece al que usa la bici.', 'Busca un ancho parecido: uno mucho más ancho roza el cuadro y uno mucho más angosto no va con la llanta.',
  '¿Qué medida dice el costado del neumático?', '["https://www.sheldonbrown.com/tire-sizing.html"]', true, true);

create function public.fit_origin_internal(p_known jsonb)
returns text language sql immutable set search_path = pg_catalog, pg_temp as $$
  select case when p_known ->> 'c' = 'verified' then 'Confirmado' when p_known ->> 's' = 'told' then 'Lo que dijo' when p_known ->> 's' = 'photo' then 'Foto'
              when p_known ->> 's' in ('catalog', 'model') then 'Modelo' when p_known ->> 's' = 'bike_type' then 'Tipo de bici'
              when p_known ->> 's' in ('record', 'wheel_size') then 'Aro anotado' when p_known ->> 's' = 'mechanic' and not p_known ? 'product' then 'Taller'
              when p_known ? 'product' or p_known ->> 's' in ('history', 'part_change', 'job_completion') then 'Lo que lleva' else 'Anotado' end
$$;
revoke all on function public.fit_origin_internal(jsonb) from public, anon, authenticated;

do $read$
declare
  v_source text := pg_get_functiondef('public.bike_fit_board_v1(uuid,text,jsonb,uuid[])'::regprocedure);
  v_old constant text := $old$             'ask', f ->> 'ask',$old$;
begin
  if (length(v_source) - length(replace(v_source, v_old, ''))) / length(v_old) <> 1 then raise exception 'La lectura no es la esperada'; end if;
  v_source := replace(v_source, v_old, $new$             'knows', case when p_family is not null or p_products is not null then (
               select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('label', public.fit_fact_label_internal(k.key), 'from', public.fit_origin_internal(k.value),
                        'sure', k.value ->> 'c' = 'verified',
                        'job', (select j.job_number from public.mechanic_jobs j where j.tenant_id = v_tenant and j.id::text = coalesce(k.value ->> 'job', k.value #>> '{because,job}')),
                        'says', case when k.value ->> 'approximate' = 'true' and jsonb_typeof(k.value -> 'v') = 'array' then (
                            select replace(trim_scale(min(v::numeric))::text, '.', ',') || ' a ' || replace(trim_scale(max(v::numeric))::text, '.', ',') || ' mm' from jsonb_array_elements_text(k.value -> 'v') v)
                          else public.fit_phrase_internal(k.key, k.value -> 'v', coalesce((select u.reads from public.fit_unions u
                            where u.is_active and u.family = f ->> 'family' and u.fact = k.key and u.reads <> '{}' order by u.place limit 1), '{}')) end))
                        order by (select min(u.place) from public.fit_unions u where u.is_active and u.family = f ->> 'family' and u.fact = k.key), k.key)
                 from jsonb_each(case when jsonb_typeof(f -> 'known') = 'object' then f -> 'known' else '{}' end) k) end,
             'ask', f ->> 'ask',$new$);
  execute v_source;
end $read$;

commit;
