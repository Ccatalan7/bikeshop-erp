select 1/(case when not exists (select 1 from pg_policies where schemaname = 'storage' and tablename = 'objects' and permissive = 'PERMISSIVE'
                                   and roles && array['anon', 'public']::name[]) then 1 else 0 end) as nadie_entra_sin_cuenta;
select 1/(case when not coalesce((select public from storage.buckets where id = 'bug-screenshots'), false) then 1 else 0 end) as el_espacio_es_privado;
select 1/(case when (select count(*) from pg_policies where schemaname = 'storage' and tablename = 'objects'
                       and policyname in ('bug_screenshots_select', 'bug_screenshots_insert', 'bug_screenshots_delete')) = 3
           then 1 else 0 end) as el_equipo_conserva_las_suyas;
