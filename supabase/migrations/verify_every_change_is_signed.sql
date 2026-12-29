-- Falla antes de 20261231161000 y pasa después.
select 1/(case when (select count(*) from pg_trigger t
                      where t.tgname = 'zz_sign_change' and not t.tgisinternal and t.tgenabled = 'O'
                        and pg_get_triggerdef(t.oid) like '%workshop_restore_effect_suppressed%') = 15 then 1 else 0 end) as quince_historias_firman;
select 1/(case when not exists (select 1 from pg_attribute a join pg_class c on c.oid = a.attrelid and c.relnamespace = 'public'::regnamespace
                                 where a.attname = 'change_actor' and a.atthasdef) then 1 else 0 end) as sin_valor_por_defecto;
select 1/(case when (public.change_door_internal('finish_chat_review')->>'kind') = 'claude'
                and (public.change_door_internal('apply_whatsapp_job_action')->>'kind') = 'customer'
                and public.change_door_internal('cualquier_otra') is null then 1 else 0 end) as las_puertas_dicen_quien;
select 1/(case when position('change_sign_internal' in pg_get_functiondef('public.mark_whatsapp_conversation_quote_sent(uuid,uuid,uuid,text,jsonb)'::regprocedure)) > 0
               then 1 else 0 end) as el_presupuesto_lo_firma_quien_lo_mando;
select 1/(case when not has_function_privilege('authenticated', 'public.change_actor_internal()', 'execute')
                and not has_function_privilege('authenticated', 'public.change_sign_internal(text,text,text,uuid)', 'execute')
                and not has_function_privilege('service_role', 'public.change_sign_internal(text,text,text,uuid)', 'execute')
               then 1 else 0 end) as nadie_firma_desde_afuera;
