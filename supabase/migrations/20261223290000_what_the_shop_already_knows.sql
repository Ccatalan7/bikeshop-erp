-- Lo que el taller ya sabe (2026-12-23, R-185): tres ajustes que mostraron 35 casos reales vueltos a contestar.
--   - «Está en revisión y todavía no se le envía el presupuesto» sonaba a excusa.
--   - Si la frase de una bici no dice para cuándo, eso le queda al equipo. Lo decide la base, no Claude: en 1 de 8 no
--     lo marcó, y la pregunta habría salido de «Hoy».
--   - «¿Aceptan tarjeta de crédito?» sale de con qué paga la gente, sin que nadie lo configure.
begin;
set local lock_timeout = '5s';

do $patch$
declare
  progress text := pg_get_functiondef('public.job_progress_for_customer_internal(uuid,uuid,timestamptz)'::regprocedure);
  bikes text := pg_get_functiondef('public.chat_after_hours_bikes_internal(public.chat_after_hours_replies)'::regprocedure);
  finish text := pg_get_functiondef('public.chat_after_hours_finish_internal(uuid,jsonb,jsonb,text,numeric,text,timestamptz)'::regprocedure);
  context text := pg_get_functiondef('public.chat_after_hours_context_internal(uuid)'::regprocedure);
  said_at constant text := $a$'está en revisión y todavía no se le envía el presupuesto'$a$;
  missing_at constant text := $a$when not bike.settled then 'para cuándo estará lista' end$a$;
  owes_at constant text := $a$  v_owes := v_kind = 'persona' or (v_kind <> 'no_responder' and coalesce((p_result->>'queda_para_el_equipo')::boolean, false));$a$;
  shop_at constant text := $a$'mapa', v_map, 'web', v_web)),$a$;
begin
  if strpos(context, 'medios_de_pago') > 0 then return; end if;
  if cardinality(string_to_array(progress, said_at)) <> 2 or cardinality(string_to_array(bikes, missing_at)) <> 2
     or cardinality(string_to_array(finish, owes_at)) <> 2 or cardinality(string_to_array(context, shop_at)) <> 2 then
    raise exception 'Revisar la definición actual de las respuestas de Claude';
  end if;
  execute replace(progress, said_at, $b$'está en revisión; el presupuesto se le envía apenas esté listo'$b$);
  execute replace(bikes, missing_at, $b$when not bike.settled and bike.progress like 'está en revisión%' then 'cuándo tendrá el presupuesto'
                                     when not bike.settled then 'para cuándo estará lista' end$b$);
  execute replace(finish, owes_at, $b$  v_owes := v_kind = 'persona' or (v_kind <> 'no_responder' and (coalesce((p_result->>'queda_para_el_equipo')::boolean, false)
    or (v_kind = 'bicicleta' and exists (select 1 from jsonb_array_elements(coalesce(v_reply.facts->'bicicletas', '[]'::jsonb)) bike
                                          where bike ? 'lo_dice_el_equipo'))));$b$);
  execute replace(context, shop_at, $b$'mapa', v_map, 'web', v_web,
      -- Con lo que de verdad se paga: cinco veces o más en cuatro meses.
      'medios_de_pago', (select jsonb_agg(lower(used.name) order by used.times desc) from (
        select method.name, count(*) as times
          from public.sales_payments payment
          join public.payment_methods method on method.id = payment.payment_method_id and method.tenant_id = payment.tenant_id
         where payment.tenant_id = v_reply.tenant_id and payment.deleted_at is null and method.is_active
           and payment.created_at between v_reply.as_of - interval '120 days' and v_reply.as_of
         group by method.name having count(*) >= 5) used))),$b$);
end
$patch$;

commit;
