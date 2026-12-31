select 1/(case when (select relrowsecurity from pg_class where oid = 'public.spoken_texts'::regclass)
                and not has_table_privilege('authenticated', 'public.spoken_texts', 'select')
                and not has_table_privilege('anon', 'public.spoken_texts', 'select')
           then 1 else 0 end) as lo_hablado_es_interno;
select 1/(case when has_function_privilege('authenticated', 'public.spoken_text_begin_v1(text)', 'execute')
                and not has_function_privilege('anon', 'public.spoken_text_begin_v1(text)', 'execute')
                and has_function_privilege('service_role', 'public.spoken_text_finish_v1(uuid, text, numeric)', 'execute')
                and not has_function_privilege('authenticated', 'public.spoken_text_finish_v1(uuid, text, numeric)', 'execute')
           then 1 else 0 end) as habla_el_equipo_y_termina_el_servidor;
select 1/(case when not exists (select 1 from unnest(array['shop_regular_internal(uuid, uuid, timestamptz, integer)', 'shop_manual_teacher_in_internal(uuid, uuid, timestamptz)',
                    'shop_manual_pending_internal(uuid, date, text)', 'shop_manual_next_internal(uuid, uuid, timestamptz)', 'spoken_text_on_internal(uuid)', 'shop_manual_body_parts_internal(text)']) f
                 where has_function_privilege('authenticated', ('public.' || f)::regprocedure, 'execute')
                    or has_function_privilege('anon', ('public.' || f)::regprocedure, 'execute'))
           then 1 else 0 end) as lo_de_adentro_no_se_llama_desde_afuera;
select 1/(case when to_regprocedure('public.shop_manual_pending_internal(uuid, date)') is null then 1 else 0 end) as queda_una_sola_lista_de_pendientes;
select 1/(case when exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'shop_manual_questions' and column_name = 'moment')
           then 1 else 0 end) as la_pregunta_sabe_su_rato;
select 1/(case when pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure) like '%''spoken_texts''%' then 1 else 0 end) as no_se_recupera_con_un_trabajo;
select 1/(case when pg_get_functiondef('public.shop_manual_v1(text, text)'::regprocedure) like '%"speak"%' then 1 else 0 end) as el_manual_dice_si_se_puede_hablar;
select 1/(case when not exists (select 1 from public.shop_manual_entries e cross join lateral public.shop_manual_body_parts_internal(e.body) parts
                 where e.retired_at is null
                   and regexp_replace(array_to_string(parts, ' '), '\s+', ' ', 'g') <> regexp_replace(btrim(e.body), '\s+', ' ', 'g'))
           then 1 else 0 end) as el_asistente_lee_cada_regla_entera;
