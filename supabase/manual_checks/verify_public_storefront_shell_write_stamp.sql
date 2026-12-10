-- 20261209235117 (R-40): la estampa del armazón de la tienda. Falla cuando
-- falta la estampa o no tiene su forma (dueño, sin ruta de búsqueda, plan
-- guardado y genérico), cuando la llave pública no la puede preguntar o PUBLIC sí,
-- cuando la pregunta con la estampa vigente arma el armazón, cuando la
-- respuesta no trae el armazón y la estampa de siempre, cuando la estampa
-- que guardaban los servidores hasta hoy no trae el armazón de vuelta, o
-- cuando el armazón lee una tabla o llama una función que la estampa no
-- nombra. Se vuelve a correr después de cambiar lo que lee el armazón:
--   scripts/db/query.sh production --file supabase/manual_checks/verify_public_storefront_shell_write_stamp.sql
-- SQL plano, sin control de transacción: corre por el camino de sólo
-- lectura, y la cuenta de llamadas por función vale para todo el archivo.

set local track_functions = 'all';

select
  to_regprocedure('public.get_public_storefront_shell_stamp_v1(uuid)')
    is not null as estampa_existe,
  (select lang.lanname
     from pg_proc fn
     join pg_language lang on lang.oid = fn.prolang
    where fn.oid = to_regprocedure(
      'public.get_public_storefront_shell_if_changed_v1(uuid,text)'))
    as lenguaje_de_la_pregunta;

-- The two functions, each with its shape: both plpgsql, so each keeps its
-- plan between calls; the stamp runs as its owner with no search path and
-- always on its generic plan, the question as whoever asks.
select 1 / (count(*) = 2)::integer as afirma_forma_de_las_dos
  from pg_proc fn
  join pg_language lang on lang.oid = fn.prolang
 where (fn.oid = to_regprocedure(
          'public.get_public_storefront_shell_stamp_v1(uuid)')
        and fn.prosecdef
        and fn.provolatile = 's'
        and fn.proconfig @> array['search_path=""',
                                  'plan_cache_mode=force_generic_plan']
        and cardinality(fn.proconfig) = 2
        and lang.lanname = 'plpgsql')
    or (fn.oid = to_regprocedure(
          'public.get_public_storefront_shell_if_changed_v1(uuid,text)')
        and not fn.prosecdef
        and fn.provolatile = 's'
        and fn.proconfig = array['search_path=public, pg_temp']
        and lang.lanname = 'plpgsql');

select 1 / (
  has_function_privilege('anon',
    'public.get_public_storefront_shell_stamp_v1(uuid)', 'EXECUTE')
  and has_function_privilege('authenticated',
    'public.get_public_storefront_shell_stamp_v1(uuid)', 'EXECUTE')
  and has_function_privilege('service_role',
    'public.get_public_storefront_shell_stamp_v1(uuid)', 'EXECUTE')
  and not has_function_privilege('public',
    'public.get_public_storefront_shell_stamp_v1(uuid)', 'EXECUTE')
  and has_function_privilege('anon',
    'public.get_public_storefront_shell_if_changed_v1(uuid,text)', 'EXECUTE')
)::integer as afirma_abierta_a_la_tienda;

-- With the stamp in force the question builds nothing: the calls of this
-- transaction, counted by Postgres. The stamp was asked (the count is on)
-- and the shell was not built.
select public.get_public_storefront_shell_if_changed_v1(
  '5443b130-cc28-45af-a420-cd500b288890',
  public.get_public_storefront_shell_stamp_v1(
    '5443b130-cc28-45af-a420-cd500b288890')) as respuesta_con_la_vigente;

select 1 / (
  (select coalesce(sum(calls), 0)
     from pg_stat_xact_user_functions
    where schemaname = 'public'
      and funcname = 'get_public_storefront_shell_stamp_v1') >= 1
  and (select coalesce(sum(calls), 0)
         from pg_stat_xact_user_functions
        where schemaname = 'public'
          and funcname = 'get_public_storefront_shell_v1') = 0
)::integer as afirma_vigente_no_arma;

-- Without a stamp: the shell as get_public_storefront_shell_v1 builds it and
-- the stamp as get_public_storefront_shell_stamp_v1 gives it, an md5 that
-- stays put while nothing is written.
select 1 / (
  (public.get_public_storefront_shell_if_changed_v1(
     '5443b130-cc28-45af-a420-cd500b288890', null) -> 'shell')
    = public.get_public_storefront_shell_v1(
        '5443b130-cc28-45af-a420-cd500b288890')
  and public.get_public_storefront_shell_if_changed_v1(
        '5443b130-cc28-45af-a420-cd500b288890', null) ->> 'stamp'
    = public.get_public_storefront_shell_stamp_v1(
        '5443b130-cc28-45af-a420-cd500b288890')
  and public.get_public_storefront_shell_stamp_v1(
        '5443b130-cc28-45af-a420-cd500b288890') ~ '^[0-9a-f]{32}$'
)::integer as afirma_armazon_y_estampa;

-- The stamp the store servers kept until today (the shell's md5) is no
-- longer current: each of them gets the shell once more.
select 1 / (
  public.get_public_storefront_shell_if_changed_v1(
    '5443b130-cc28-45af-a420-cd500b288890',
    md5(public.get_public_storefront_shell_v1(
      '5443b130-cc28-45af-a420-cd500b288890')::text)) ? 'shell'
)::integer as afirma_estampa_vieja_trae_armazon;

-- Each shop has its own.
select 1 / (
  public.get_public_storefront_shell_stamp_v1(
    '5443b130-cc28-45af-a420-cd500b288890')
  <> public.get_public_storefront_shell_stamp_v1(
    '00000000-0000-4000-8000-000000000000')
)::integer as afirma_estampa_por_tienda;

-- Every table the shell's functions read (following their bodies from the
-- question the server asks) is in the stamp, by its rows and by its
-- policies, and every function on that path is in its code list.
with recursive
fn as (
  select p.proname::text collate "C" as proname, p.prosrc
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
   where n.nspname in ('public', 'private')
     and p.prokind = 'f'
),
names as (select distinct proname from fn),
walk(proname, depth) as (
  select 'get_public_storefront_shell_if_changed_v1'::text collate "C", 0
  union
  select callee.proname, w.depth + 1
    from walk w
    join fn caller on caller.proname = w.proname
    join names callee
      on callee.proname <> caller.proname
     and length(callee.proname) > 5
     and caller.prosrc ~ ('(^|[^a-z_0-9])' || callee.proname || '\s*\(')
   where w.depth < 8
),
reached as (select distinct proname from walk),
read as (
  select distinct t.relname::text as relname
    from reached x
    join fn f on f.proname = x.proname
    join pg_class t
      on t.relnamespace = 'public'::regnamespace
     and t.relkind in ('r', 'p', 'v', 'm')
     and f.prosrc ~ ('(^|[^a-z_0-9.''"])(public\.)?' || t.relname
                     || '($|[^a-z_0-9(''"])')
   where x.proname <> 'get_public_storefront_shell_stamp_v1'
),
stamp as (
  select coalesce((
    select p.prosrc from pg_proc p
     where p.oid = to_regprocedure(
       'public.get_public_storefront_shell_stamp_v1(uuid)')), '') as body
),
missing_tables as (
  select relname
    from read, stamp
   where not (stamp.body ~ ('public\.' || relname || '($|[^a-z_0-9])')
              and stamp.body ~ ('''' || relname || ''''))
),
missing_functions as (
  select proname
    from reached, stamp
   where not stamp.body ~ ('''' || proname || '''')
)
-- The failure names what is missing: a cast that cannot be made, so the
-- error carries the list instead of a bare «division by zero».
select (select count(*) from reached) as funciones_seguidas,
       (select count(*) from read) as tablas_leidas,
       case
         when (select count(*) from reached) < 7
           or (select count(*) from read) < 10
           then ('el recorrido no alcanzó el armazón: '
                 || (select count(*) from reached) || ' funciones, '
                 || (select count(*) from read) || ' tablas')::integer
         when exists (select 1 from missing_tables)
           then ('tablas que el armazón lee y la estampa no nombra: '
                 || (select string_agg(relname, ', ' order by relname)
                       from missing_tables))::integer
         when exists (select 1 from missing_functions)
           then ('funciones del armazón que la estampa no nombra: '
                 || (select string_agg(proname, ', ' order by proname)
                       from missing_functions))::integer
         else 1
       end as afirma_todo_en_la_estampa;

-- As the store's own key: with the stamp in force, only the stamp. The role
-- holds to the end of this file.
select set_config('role', 'anon', true);

select 1 / (
  public.get_public_storefront_shell_if_changed_v1(
    '5443b130-cc28-45af-a420-cd500b288890',
    public.get_public_storefront_shell_stamp_v1(
      '5443b130-cc28-45af-a420-cd500b288890'))
  = jsonb_build_object('stamp', public.get_public_storefront_shell_stamp_v1(
      '5443b130-cc28-45af-a420-cd500b288890'))
)::integer as afirma_como_la_tienda;
