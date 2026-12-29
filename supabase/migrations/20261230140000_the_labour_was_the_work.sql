-- La mano de obra también es el trabajo hecho (2026-12-29).
--
-- «Hoy» decía «Quedó sin hacer» del cambio de transmisión de una bici ya terminada: el
-- cliente trajo las piezas y el taller cobró la instalación como «Mecánica media». Desde
-- junio, 12 de los 27 avisos así eran de trabajos con esa mano de obra general, y casi todos
-- estaban hechos. Quien entrega le habría dicho al cliente que no se lo hicieron.
--
--   * Desde que un trabajo está en el taller, su mano de obra general cuenta por lo que se
--     pidió cambiar o arreglar. Mientras se arma el presupuesto, lo que falta se sigue viendo.
--   * Una línea escrita a mano con el nombre de la pieza («Pastillas para freno XT») es esa
--     pieza, aunque se haya anotado como servicio. «Armado de bicicleta» es el armado pedido;
--     «Recarga de tubeless», el tubeless; «Inflado de rueda», inflarlas.
--   * «Cambiar piola del freno + instalación de funda»: la funda es de esa piola, no de los
--     cambios.

begin;

set local lock_timeout = '5s';
set local statement_timeout = '60s';

create function pg_temp.patch_function(p_function regprocedure, p_edits jsonb)
returns void language plpgsql as $patch$
declare
  v_source text := pg_get_functiondef(p_function);
  v_edit jsonb;
begin
  for v_edit in select value from jsonb_array_elements(p_edits) loop
    if cardinality(string_to_array(v_source, v_edit ->> 0)) <> 2 then
      raise exception 'Revisar %: %', p_function, left(v_edit ->> 0, 90);
    end if;
    v_source := replace(v_source, v_edit ->> 0, v_edit ->> 1);
  end loop;
  execute v_source;
end
$patch$;

create function public.is_general_labour_internal(p_name text)
returns boolean
language sql immutable
set search_path to 'pg_catalog', 'pg_temp'
as $function$
  select translate(lower(coalesce(p_name, '')), 'áéíóúüñ', 'aeiouun')
         ~ '^\s*(mecanica (basica|media|mayor|avanzada)|instalacion de piezas)'
$function$;
comment on function public.is_general_labour_internal(text) is
  'Mano de obra que no dice de qué pieza es: con ella se cobra instalar lo que trae el cliente.';
revoke all on function public.is_general_labour_internal(text) from public, anon, authenticated, service_role;

select pg_temp.patch_function('public.job_request_rules_internal()', jsonb_build_array(
  jsonb_build_array($a$'/ ruedas / neumaticos', null, '(neumatic|cubierta)')$a$,
                    $b$'/ ruedas / neumaticos', null, '(neumatic|cubierta|\minflado\M)')$b$)));

select pg_temp.patch_function('public.job_request_gaps_internal(text, jsonb, boolean, jsonb)', jsonb_build_array(
  jsonb_build_array($a$                                   or lines.name ~ '(cambio|reemplaz|instalac|reposic|repon)'))$a$,
                    $b$                                   or lines.name ~ '(cambio|reemplaz|instalac|reposic|repon|\marmado|\mrecarga)'
                                   -- Escrita a mano, con el nombre de la pieza.
                                   or (lines.path is null
                                       and lines.name !~ '(mantenc|regulac|ajuste|limpie|revisi|centrad|purga|sangra|lubric)')))$b$)));

select pg_temp.patch_function('public.job_request_asks_internal(text)', jsonb_build_array(
  jsonb_build_array($a$      or (v_break = 'W' and v_last_brakes and (strpos(v_piece, 'cambio') = 0 or$a$,
                    $b$      -- «… piola del freno + instalación de funda»: la funda es de esa piola.
      or (strpos(v_piece, 'funda') > 0 and strpos(v_piece, 'cambio') = 0
          and coalesce(v_keys[cardinality(v_keys)] = 'brake_cables:brakes', false))
      or (v_break = 'W' and v_last_brakes and (strpos(v_piece, 'cambio') = 0 or$b$)));

select pg_temp.patch_function('public.job_request_gaps_saved_internal(uuid, uuid[], boolean)', jsonb_build_array(
  jsonb_build_array($a$           scope.request, scope.shares, scope.with_gone, job.created_at
$a$, $b$           scope.request, scope.shares, scope.with_gone, job.created_at,
           -- En el taller o ya hecho, la mano de obra general es lo que se pidió.
           coalesce(status.stage, public.job_status_default_stage(job.status)) in ('taller', 'para_retirar', 'cerrado')
             and exists (select 1 from public.mechanic_job_items item
                          where item.tenant_id = p_tenant_id and item.job_id = job.id
                            and (item.job_bike_id is null or item.job_bike_id = any (scope.shares))
                            and public.is_general_labour_internal(item.product_name)) as labour
$b$),
  jsonb_build_array($a$     where scope.first
$a$, $b$      left join public.job_statuses status on status.id = job.status_id and status.tenant_id = p_tenant_id
     where scope.first
$b$),
  jsonb_build_array($a$bikes.data), lines.list) gap
$a$, $b$bikes.data), lines.list) gap
     where not (asked.labour and gap.reason in ('Cambio pedido', 'Servicio pedido'))
$b$)));

commit;
