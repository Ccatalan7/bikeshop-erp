-- La base avisa cuando se está ahogando.
--
-- El 2026-12-03 un rastreador ahogó la base durante 96 minutos (17:57 a
-- 19:33) y lo primero que supo el dueño fue el correo de Supabase, hora y
-- media después. «No podemos seguir con este tipo de problemas.»
--
-- La señal ya estaba en la base: cuando no da abasto, sus propias tareas
-- programadas parten tarde o no parten. En un día normal, de las ~84 corridas
-- de cada diez minutos ninguna parte más de 3 segundos después de su minuto
-- (mediana 0,24 s) y ninguna falla; esa tarde fueron 76 de 84 —40 con «job
-- startup timeout» y 36 tarde— desde el primer tramo. Medido sobre los ocho
-- días que guarda `cron.job_run_details`: con la regla de abajo habría sonado
-- el 26 de noviembre (15:30) y el 3 de diciembre, y ningún otro día.
--
-- La regla: en los últimos diez minutos, al menos el 30 % de las corridas
-- partió tarde o no partió, y en los últimos cinco sigue siendo al menos el
-- 25 %. Un tropiezo de un tramo solo (30 de noviembre, 10 corridas) no suena.
--
-- Qué hace: cada cinco minutos `database_strain_watch_v1` mira esa cuenta. Si
-- la base está ahogada deja un aviso del ERP para cada administrador activo
-- —no para todo el taller— y pide el push al teléfono (`push-notification`,
-- tipo DATABASE_STRAIN, que relee el aviso y dice lo mismo). A lo más uno por
-- hora por persona: el que avisa no tiene que sumarse al problema.
--
-- Corre dentro de la misma base que vigila, a propósito: aquella tarde las
-- tareas partían tarde pero cuatro de cada cinco partían. Lo que no cubre es
-- una base caída del todo; de eso avisa la tienda con sus 503 y Supabase.

begin;

-- ---------------------------------------------------------------------------
-- 1. El veredicto, con los números medidos
-- ---------------------------------------------------------------------------

create or replace function public.database_strain_verdict_internal(
  p_runs integer,
  p_bad integer,
  p_recent_runs integer,
  p_recent_bad integer
)
returns boolean
language sql
immutable
set search_path = pg_catalog
as $$
  select coalesce(p_runs, 0) >= 20
     and coalesce(p_bad, 0) * 100 >= 30 * coalesce(p_runs, 0)
     and coalesce(p_recent_runs, 0) > 0
     and coalesce(p_recent_bad, 0) * 100 >= 25 * coalesce(p_recent_runs, 0)
$$;

comment on function public.database_strain_verdict_internal(integer, integer, integer, integer) is
  'Si la base está ahogada: de las corridas programadas de los últimos 10 minutos, al menos el 30 % partió tarde o no partió, y de las de los últimos 5, al menos el 25 %. Con menos de 20 corridas no opina.';

-- ---------------------------------------------------------------------------
-- 2. La lectura: qué pasó con las tareas programadas
-- ---------------------------------------------------------------------------

-- Una corrida «mala» es una que no pudo partir (`failed`) o que partió más de
-- 3 segundos después de su minuto. Sólo cuentan las tareas con horario de
-- cron: una de «cada N segundos» parte a cualquier segundo y no dice nada.
-- Se leen las últimas corridas por su número, no la tabla entera: guarda una
-- semana (~93.000 filas) y no tiene índice por hora.
create or replace function public.database_strain_reading_internal(
  p_now timestamptz default clock_timestamp()
)
returns jsonb
language sql
stable
security definer
set search_path = pg_catalog, public, cron
as $$
  with recent as (
    select d.start_time,
           (d.status = 'failed'
             or extract(epoch from d.start_time - date_trunc('minute', d.start_time)) > 3) as bad
      from cron.job_run_details d
      left join cron.job j on j.jobid = d.jobid
     where d.runid > (select coalesce(max(runid), 0) from cron.job_run_details) - 2000
       and d.start_time >= p_now - interval '10 minutes'
       and d.start_time < p_now
       and coalesce(j.schedule, '') !~* 'second'
  ), counted as (
    select count(*)::integer as runs,
           (count(*) filter (where bad))::integer as bad,
           (count(*) filter (where start_time >= p_now - interval '5 minutes'))::integer as recent_runs,
           (count(*) filter (where bad and start_time >= p_now - interval '5 minutes'))::integer as recent_bad
      from recent
  )
  select jsonb_build_object(
           'at', p_now,
           'runs', runs,
           'bad', bad,
           'recent_runs', recent_runs,
           'recent_bad', recent_bad,
           'strained', public.database_strain_verdict_internal(runs, bad, recent_runs, recent_bad)
         )
    from counted
$$;

comment on function public.database_strain_reading_internal(timestamptz) is
  'Cuántas tareas programadas corrieron en los 10 minutos antes de p_now y cuántas partieron tarde (más de 3 s) o no partieron, con el veredicto. Con otra hora, dice qué habría visto entonces mientras el historial de cron la conserve.';

-- ---------------------------------------------------------------------------
-- 3. El aviso: uno por administrador, a lo más uno por hora
-- ---------------------------------------------------------------------------

-- Mismo contrato que los demás avisos al teléfono (20261121150000,
-- 20261122030000): el secreto vive en Vault, sin secreto no se encola el push
-- y un fallo del push nunca hace fallar el aviso del ERP.
create or replace function public.database_strain_alert_internal(
  p_reading jsonb,
  p_now timestamptz default clock_timestamp()
)
returns integer
language plpgsql
security definer
set search_path = public, vault, net, pg_catalog
as $$
declare
  v_admin record;
  v_notice_id uuid;
  v_created integer := 0;
  v_webhook_secret text;
  v_body text;
begin
  if not coalesce((p_reading->>'strained')::boolean, false) then
    return 0;
  end if;

  v_body := 'El ERP y la tienda pueden responder lento. En los últimos 10 minutos, '
    || coalesce(p_reading->>'bad', '0') || ' de ' || coalesce(p_reading->>'runs', '0')
    || ' tareas automáticas partieron tarde o no partieron.';

  begin
    select secret.decrypted_secret
      into v_webhook_secret
      from vault.decrypted_secrets secret
     where secret.name = 'push_notification_webhook_secret'
       and nullif(secret.decrypted_secret, '') is not null
     order by secret.created_at desc
     limit 1;
  exception
    when others then
      v_webhook_secret := null;
  end;

  for v_admin in
    select profile.tenant_id, profile.user_id
      from public.user_profiles profile
     where profile.role = 'admin'
       and coalesce(profile.is_active, true)
       and profile.user_id is not null
       and profile.tenant_id is not null
     order by profile.tenant_id, profile.user_id
  loop
    -- Una hora de silencio por persona: ya sabe. Se mide con la hora del
    -- hecho, que es la que este aviso escribe (`occurred_at` = p_now).
    continue when exists (
      select 1
        from public.erp_notifications notice
       where notice.tenant_id = v_admin.tenant_id
         and notice.type = 'database_strain'
         and notice.recipient_user_id = v_admin.user_id
         and notice.occurred_at > p_now - interval '60 minutes'
    );

    insert into public.erp_notifications (
      tenant_id, type, title, body, route, entity_type, entity_id,
      severity, data, recipient_user_id, occurred_at
    ) values (
      v_admin.tenant_id,
      'database_strain',
      'La base de datos está lenta',
      v_body,
      null,
      'database_strain',
      gen_random_uuid(),
      'warning',
      p_reading,
      v_admin.user_id,
      p_now
    )
    returning id into v_notice_id;
    v_created := v_created + 1;

    if nullif(v_webhook_secret, '') is not null then
      begin
        perform net.http_post(
          url := 'https://xzdvtzdqjeyqxnkqprtf.supabase.co/functions/v1/push-notification',
          headers := jsonb_build_object(
            'Content-Type', 'application/json',
            'x-push-webhook-secret', v_webhook_secret
          ),
          body := jsonb_build_object(
            'type', 'DATABASE_STRAIN',
            'table', 'erp_notifications',
            'schema', 'public',
            'record', jsonb_build_object(
              'id', v_notice_id,
              'tenant_id', v_admin.tenant_id
            )
          ),
          timeout_milliseconds := 5000
        );
      exception
        when others then
          raise warning 'Database strain push alert could not be queued';
      end;
    end if;
  end loop;

  return v_created;
end;
$$;

comment on function public.database_strain_alert_internal(jsonb, timestamptz) is
  'Con una lectura que dice que la base está ahogada, deja un aviso del ERP para cada administrador activo de cada taller (a lo más uno por hora por persona) y pide su push. Devuelve cuántos avisos dejó.';

-- ---------------------------------------------------------------------------
-- 4. La pasada
-- ---------------------------------------------------------------------------

create or replace function public.database_strain_watch_v1()
returns jsonb
language plpgsql
security definer
set search_path = public, pg_catalog
as $$
declare
  v_reading jsonb := public.database_strain_reading_internal();
begin
  return v_reading || jsonb_build_object(
    'notices', public.database_strain_alert_internal(v_reading)
  );
end;
$$;

comment on function public.database_strain_watch_v1() is
  'La pasada de cada 5 minutos: lee cómo partieron las tareas programadas y, si la base está ahogada, avisa a los administradores.';

revoke all on function public.database_strain_verdict_internal(integer, integer, integer, integer)
  from public, anon, authenticated;
revoke all on function public.database_strain_reading_internal(timestamptz)
  from public, anon, authenticated;
revoke all on function public.database_strain_alert_internal(jsonb, timestamptz)
  from public, anon, authenticated, service_role;
revoke all on function public.database_strain_watch_v1()
  from public, anon, authenticated, service_role;

-- Dos minutos después de cada múltiplo de cinco: a las :00 y :05 ya parten
-- las demás, y el que vigila no tiene que llegar justo en el tumulto.
do $$
declare
  v_job record;
begin
  if to_regprocedure('cron.schedule(text,text,text)') is null then
    raise notice 'pg_cron unavailable; the database strain watch was not scheduled';
    return;
  end if;
  for v_job in
    select jobid from cron.job where jobname = 'vinabike_database_strain_watch'
  loop
    perform cron.unschedule(v_job.jobid);
  end loop;
  perform cron.schedule(
    'vinabike_database_strain_watch',
    '2-59/5 * * * *',
    $job$select public.database_strain_watch_v1()$job$
  );
end
$$;

commit;
