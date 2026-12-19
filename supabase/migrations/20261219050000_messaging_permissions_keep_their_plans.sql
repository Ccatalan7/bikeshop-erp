-- R-133 · Los permisos de la mensajería guardan su plan (2026-12-19).
--
-- Abrir una conversación cuesta 46 ms en la base para 41 mensajes, y 37 son preguntar permiso: cada
-- mensaje pregunta dos veces si la persona puede verlo, una por su política y otra por la de su
-- conversación. Las preguntas son triviales (0,03 ms), pero estaban escritas como `language sql`
-- con `SET` y `security definer`, y PostgreSQL 17 vuelve a planificar una función así cada vez que
-- la llama otra función: 0,20 ms. Es la causa de R-132, pagada por fila.
--
-- Las mismas 18 preguntas, palabra por palabra, dentro de `return (…)` en plpgsql, que guarda el
-- plan por conexión. Las políticas no cambian. El 2026-12-04 se había medido «~0,5 ms por
-- conversación» y se rodeó en la bandeja (`20261204050000`) sin ver la causa.
-- Prueba: supabase/tests/messaging_permissions_keep_their_plans.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261219050000_messaging_permissions_keep_their_plans.sql

begin;

set local lock_timeout = '5s';

-- La versión de hoy, o la que deja este archivo: así se puede completar un despliegue a medias.
do $guard$
declare
  v_changed text;
begin
  select string_agg(expected.fn, ', ') into v_changed
    from (values
      ('public.messaging_attachment_storage_can_delete(text,text)', '56fa809e360fbc5ce18f6dab9e734a82', '399384c29a93c4f920a5e40203770521'),
      ('public.messaging_context_belongs_to_tenant(text,uuid,uuid)', 'b0f98ca838dda304a9314ebf240b84c2', '4347ad4311f0eb1929bf980221fe9f9c'),
      ('public.messaging_context_customer_id(text,uuid,uuid)', '2152f7b4c1717c696f58d6e22ce935da', '55221ced5c1a572df92dee71854c9ca1'),
      ('public.messaging_context_entity_exists_any_tenant(text,uuid)', '7cef1ec34e8036a62d1f8dc967f409cb', '294bca2f74b1de8ac3c92746fef23ccb'),
      ('public.messaging_is_customer_in_tenant(uuid)', 'a912ccf9abbec2ab5d6c680a9f9fbf8c', '7950588b879e7b6e6fb2d856d171fd85'),
      ('public.messaging_is_staff_in_tenant(uuid)', '69ed28f311af0e39d3b0d4fbe6eff2e7', '4613c8c60a19e7b7762cece3211534e7'),
      ('public.messaging_user_belongs_to_tenant(uuid,uuid)', 'e426c299d3f5be455dd0f99b0c1c68b3', '20167552de2e7cc02bb9bf11773383cb'),
      ('public.messaging_can_manage_conversation(uuid)', '9d2ab57b25fdf373763662692db1cdf3', '84957412cb2b0b2496da4dafe20f4cea'),
      ('public.messaging_context_customer_user_id(text,uuid,uuid)', '45d3f163804cb1b5af4ebe5fa163dbbf', 'd1aa7cdcad333eefaddc48e23afaafe8'),
      ('public.messaging_customer_can_reference_context(text,uuid,uuid)', '6d5a27db2a8875d402116f69445c2b12', '156634acbf3d1eee34ef4efe70a6067e'),
      ('public.messaging_is_conversation_participant(uuid)', '960f050e85468144f62b38d757205f61', '640ed9af5a8c9c0763a9d5bdf2b2bd08'),
      ('public.messaging_can_access_conversation(uuid)', '24fd369844fcffbf2ad80eeb592792ac', 'a3296d2fd9cd0ee89178234d2740b71f'),
      ('public.messaging_can_read_conversation_messages(uuid)', '001288d4c9d23222ce0a14500d586444', '191b0156b1ff5fd102882239a0a28d4c'),
      ('public.messaging_is_customer_counterparty(uuid,uuid,uuid)', '0c56a4f555aff32db66c314267dc90c5', '128eea5327739e7f072679aee73056a9'),
      ('public.messaging_attachment_storage_can_read(text,text)', '753b09a4f2dff35a94531ed87ce07ff4', '28e4fee09b8d60f3047c4bf556e48de9'),
      ('public.messaging_can_add_participant(uuid,uuid,uuid)', 'de9b5192f5281d400c1ee190df213851', '7923a5a104baef2160200e05ee03c0a6'),
      ('public.messaging_can_write_conversation(uuid)', '969c392fe34edbb70ecbcfb0d489e0ae', '102d45b38dcabac5555b675a636d4de6'),
      ('public.messaging_attachment_storage_can_insert(text,text)', '067f95f49cba1daf80573ac4551bee84', '4323687d7423ac0513418fbe51c1d548')
    ) expected(fn, body, left_by_this)
   where not exists (
     select 1 from pg_proc p
      where p.oid = expected.fn::regprocedure
        and md5(p.prosrc) in (expected.body, expected.left_by_this));
  if v_changed is not null then
    raise exception 'Changed since 2026-12-19, review before patching: %', v_changed;
  end if;
end;
$guard$;

-- Lo que responde cada cuenta de cada conversación, y lo demás de cada función, se guarda antes de
-- cambiar ninguna: se llaman entre ellas.
create temp table attributes_before on commit drop as
  select p.oid, p.proname, p.proowner, p.prosecdef, p.provolatile, p.proisstrict, p.procost, p.proparallel,
         p.proleakproof, p.proconfig, p.proacl, p.prorettype, p.proargtypes, p.proargnames, p.pronargdefaults
    from pg_proc p
   where p.pronamespace = 'public'::regnamespace and p.proname like 'messaging\_%';

create function pg_temp.messaging_answers() returns table (account uuid, conversation uuid, answers text)
language plpgsql as $$
#variable_conflict use_column
declare
  v_account uuid;
begin
  for v_account in select u.id from auth.users u union all select null::uuid loop
    perform set_config('request.jwt.claim.sub', coalesce(v_account::text, ''), true);
    perform set_config('request.jwt.claims', case when v_account is null then '{}'
      else json_build_object('sub', v_account, 'role', 'authenticated')::text end, true);
    return query
      select v_account, c.id, concat_ws(',',
               public.messaging_can_access_conversation(c.id),
               public.messaging_can_read_conversation_messages(c.id),
               public.messaging_can_write_conversation(c.id),
               public.messaging_can_manage_conversation(c.id),
               public.messaging_is_conversation_participant(c.id),
               public.messaging_is_staff_in_tenant(c.tenant_id),
               public.messaging_is_customer_in_tenant(c.tenant_id),
               public.messaging_user_belongs_to_tenant(v_account, c.tenant_id),
               public.messaging_can_add_participant(c.id, v_account, c.tenant_id))
        from public.conversations c;
  end loop;
  perform set_config('request.jwt.claim.sub', '', true);
  perform set_config('request.jwt.claims', '{}', true);
end;
$$;
create temp table answers_before on commit drop as select * from pg_temp.messaging_answers();

CREATE OR REPLACE FUNCTION public.messaging_attachment_storage_can_delete(p_bucket text, p_path text)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
begin
  return (
    select auth.uid() is not null
      and p_bucket = 'chat-attachments'
      and exists (
        select 1
        from public.messaging_attachments attachment
        where attachment.storage_bucket = p_bucket
          and attachment.storage_path = p_path
          and attachment.status in ('failed', 'quarantined')
          and attachment.created_by = auth.uid()
      )
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.messaging_context_belongs_to_tenant(p_context_type text, p_context_id uuid, p_tenant_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
begin
  return (
    select case lower(coalesce(p_context_type, ''))
      when 'job' then exists (
        select 1 from public.mechanic_jobs row
        where row.id = p_context_id and row.tenant_id = p_tenant_id
      )
      when 'invoice' then exists (
        select 1 from public.sales_invoices row
        where row.id = p_context_id and row.tenant_id = p_tenant_id
      )
      when 'bike' then exists (
        select 1 from public.bikes row
        where row.id = p_context_id and row.tenant_id = p_tenant_id
      )
      when 'product' then exists (
        select 1 from public.products row
        where row.id = p_context_id and row.tenant_id = p_tenant_id
      )
      when 'order' then exists (
        select 1 from public.online_orders row
        where row.id = p_context_id and row.tenant_id = p_tenant_id
      )
      when 'customer' then exists (
        select 1 from public.customers row
        where row.id = p_context_id and row.tenant_id = p_tenant_id
      )
      when 'supplier' then exists (
        select 1 from public.suppliers row
        where row.id = p_context_id and row.tenant_id = p_tenant_id
      )
      when 'purchase_invoice' then exists (
        select 1 from public.purchase_invoices row
        where row.id = p_context_id and row.tenant_id = p_tenant_id
      )
      when 'task' then exists (
        select 1 from public.smart_tasks row
        where row.id = p_context_id and row.tenant_id = p_tenant_id
      )
      else false
    end
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.messaging_context_customer_id(p_context_type text, p_context_id uuid, p_tenant_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
begin
  return (
    select case lower(coalesce(p_context_type, ''))
      when 'customer' then (
        select customer.id
        from public.customers customer
        where customer.id = p_context_id
          and customer.tenant_id = p_tenant_id
      )
      when 'job' then (
        select job.customer_id
        from public.mechanic_jobs job
        where job.id = p_context_id
          and job.tenant_id = p_tenant_id
      )
      when 'invoice' then (
        select invoice.customer_id
        from public.sales_invoices invoice
        where invoice.id = p_context_id
          and invoice.tenant_id = p_tenant_id
      )
      when 'bike' then (
        select bike.customer_id
        from public.bikes bike
        where bike.id = p_context_id
          and bike.tenant_id = p_tenant_id
      )
      when 'order' then (
        select online_order.customer_id
        from public.online_orders online_order
        where online_order.id = p_context_id
          and online_order.tenant_id = p_tenant_id
      )
      else null::uuid
    end
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.messaging_context_entity_exists_any_tenant(p_context_type text, p_context_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
begin
  return (
    select case lower(coalesce(p_context_type, ''))
      when 'job' then exists (
        select 1 from public.mechanic_jobs row where row.id = p_context_id
      )
      when 'invoice' then exists (
        select 1 from public.sales_invoices row where row.id = p_context_id
      )
      when 'bike' then exists (
        select 1 from public.bikes row where row.id = p_context_id
      )
      when 'product' then exists (
        select 1 from public.products row where row.id = p_context_id
      )
      when 'order' then exists (
        select 1 from public.online_orders row where row.id = p_context_id
      )
      when 'customer' then exists (
        select 1 from public.customers row where row.id = p_context_id
      )
      when 'supplier' then exists (
        select 1 from public.suppliers row where row.id = p_context_id
      )
      when 'purchase_invoice' then exists (
        select 1 from public.purchase_invoices row where row.id = p_context_id
      )
      else false
    end
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.messaging_is_customer_in_tenant(p_tenant_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
begin
  return (
    select auth.uid() is not null
      and p_tenant_id is not null
      and exists (
        select 1
        from public.customers customer
        join public.tenants tenant
          on tenant.id = customer.tenant_id
         and tenant.is_active is true
        where customer.auth_user_id = auth.uid()
          and customer.tenant_id = p_tenant_id
          and customer.is_active is true
      )
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.messaging_is_staff_in_tenant(p_tenant_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
begin
  return (
    select auth.uid() is not null
      and p_tenant_id is not null
      and exists (
        select 1
        from public.user_profiles profile
        join public.tenants tenant
          on tenant.id = profile.tenant_id
         and tenant.is_active is true
        where profile.user_id = auth.uid()
          and profile.tenant_id = p_tenant_id
          and profile.is_active is true
      )
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.messaging_user_belongs_to_tenant(p_user_id uuid, p_tenant_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
begin
  return (
    select p_user_id is not null
      and p_tenant_id is not null
      and exists (
        select 1
        from public.tenants tenant
        where tenant.id = p_tenant_id
          and tenant.is_active is true
      )
      and (
        exists (
          select 1
          from public.user_profiles profile
          where profile.user_id = p_user_id
            and profile.tenant_id = p_tenant_id
            and profile.is_active is true
        )
        or exists (
          select 1
          from public.customers customer
          where customer.auth_user_id = p_user_id
            and customer.tenant_id = p_tenant_id
            and customer.is_active is true
        )
      )
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.messaging_can_manage_conversation(p_conversation_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
begin
  return (
    select auth.uid() is not null
      and exists (
        select 1
        from public.conversations conversation
        join public.tenants tenant
          on tenant.id = conversation.tenant_id
         and tenant.is_active is true
        where conversation.id = p_conversation_id
          and public.messaging_user_belongs_to_tenant(
            auth.uid(),
            conversation.tenant_id
          )
          and (
            (
              conversation.type = 'support'
              and public.messaging_is_staff_in_tenant(conversation.tenant_id)
            )
            or (
              conversation.type = 'internal'
              and exists (
                select 1
                from public.conversation_participants participant
                where participant.conversation_id = conversation.id
                  and participant.user_id = auth.uid()
                  and participant.tenant_id = conversation.tenant_id
                  and participant.role = 'admin'
              )
            )
          )
      )
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.messaging_context_customer_user_id(p_context_type text, p_context_id uuid, p_tenant_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
begin
  return (
    select customer.auth_user_id
    from public.customers customer
    where customer.id = public.messaging_context_customer_id(
        p_context_type,
        p_context_id,
        p_tenant_id
      )
      and customer.tenant_id = p_tenant_id
      and coalesce(customer.is_active, true)
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.messaging_customer_can_reference_context(p_context_type text, p_context_id uuid, p_tenant_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
begin
  return (
    select public.messaging_is_customer_in_tenant(p_tenant_id)
      and public.messaging_context_belongs_to_tenant(
        p_context_type,
        p_context_id,
        p_tenant_id
      )
      and case lower(coalesce(p_context_type, ''))
        when 'customer' then exists (
          select 1 from public.customers customer
          where customer.id = p_context_id
            and customer.tenant_id = p_tenant_id
            and customer.auth_user_id = auth.uid()
        )
        when 'job' then exists (
          select 1
          from public.mechanic_jobs job
          join public.customers customer on customer.id = job.customer_id
          where job.id = p_context_id
            and job.tenant_id = p_tenant_id
            and customer.tenant_id = p_tenant_id
            and customer.auth_user_id = auth.uid()
        )
        when 'invoice' then exists (
          select 1
          from public.sales_invoices invoice
          join public.customers customer on customer.id = invoice.customer_id
          where invoice.id = p_context_id
            and invoice.tenant_id = p_tenant_id
            and customer.tenant_id = p_tenant_id
            and customer.auth_user_id = auth.uid()
        )
        when 'bike' then exists (
          select 1
          from public.bikes bike
          join public.customers customer on customer.id = bike.customer_id
          where bike.id = p_context_id
            and bike.tenant_id = p_tenant_id
            and customer.tenant_id = p_tenant_id
            and customer.auth_user_id = auth.uid()
        )
        when 'order' then exists (
          select 1
          from public.online_orders online_order
          join public.customers customer on customer.id = online_order.customer_id
          where online_order.id = p_context_id
            and online_order.tenant_id = p_tenant_id
            and customer.tenant_id = p_tenant_id
            and customer.auth_user_id = auth.uid()
        )
        when 'product' then true
        else false
      end
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.messaging_is_conversation_participant(p_conversation_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
begin
  return (
    select auth.uid() is not null
      and exists (
        select 1
        from public.conversation_participants participant
        join public.conversations conversation
          on conversation.id = participant.conversation_id
         and conversation.tenant_id = participant.tenant_id
        join public.tenants tenant
          on tenant.id = conversation.tenant_id
         and tenant.is_active is true
        where participant.conversation_id = p_conversation_id
          and participant.user_id = auth.uid()
          and public.messaging_user_belongs_to_tenant(
            auth.uid(),
            conversation.tenant_id
          )
          and (
            conversation.counterparty_type <> 'supplier'
            or public.messaging_is_staff_in_tenant(conversation.tenant_id)
          )
      )
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.messaging_can_access_conversation(p_conversation_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
begin
  return (
    select auth.uid() is not null
      and exists (
        select 1
        from public.conversations conversation
        join public.tenants tenant
          on tenant.id = conversation.tenant_id
         and tenant.is_active is true
        where conversation.id = p_conversation_id
          and public.messaging_user_belongs_to_tenant(
            auth.uid(),
            conversation.tenant_id
          )
          and (
            (
              conversation.type = 'internal'
              and (
                public.messaging_is_conversation_participant(conversation.id)
                or (
                  conversation.created_by = auth.uid()
                  and public.messaging_is_staff_in_tenant(
                    conversation.tenant_id
                  )
                  and not exists (
                    select 1
                    from public.conversation_participants any_participant
                    where any_participant.conversation_id = conversation.id
                  )
                )
              )
            )
            or (
              conversation.type = 'support'
              and (
                public.messaging_is_staff_in_tenant(conversation.tenant_id)
                or (
                  conversation.counterparty_type = 'customer'
                  and public.messaging_is_customer_in_tenant(
                    conversation.tenant_id
                  )
                  and (
                    public.messaging_is_conversation_participant(
                      conversation.id
                    )
                    or conversation.created_by = auth.uid()
                  )
                )
              )
            )
          )
      )
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.messaging_can_read_conversation_messages(p_conversation_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
begin
  return (
    select auth.uid() is not null
      and exists (
        select 1
        from public.conversations conversation
        join public.tenants tenant
          on tenant.id = conversation.tenant_id
         and tenant.is_active is true
        where conversation.id = p_conversation_id
          and public.messaging_user_belongs_to_tenant(
            auth.uid(),
            conversation.tenant_id
          )
          and (
            (
              conversation.type = 'internal'
              and public.messaging_is_conversation_participant(conversation.id)
            )
            or (
              conversation.type = 'support'
              and (
                public.messaging_is_staff_in_tenant(conversation.tenant_id)
                or (
                  conversation.counterparty_type = 'customer'
                  and public.messaging_is_customer_in_tenant(
                    conversation.tenant_id
                  )
                  and public.messaging_is_conversation_participant(
                    conversation.id
                  )
                )
              )
            )
          )
      )
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.messaging_is_customer_counterparty(p_conversation_id uuid, p_user_id uuid, p_tenant_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
begin
  return (
    select auth.uid() is not null
      and exists (
        select 1
        from public.conversations conversation
        join public.customers target_customer
          on target_customer.auth_user_id = p_user_id
         and target_customer.tenant_id = conversation.tenant_id
         and coalesce(target_customer.is_active, true)
        where conversation.id = p_conversation_id
          and conversation.tenant_id = p_tenant_id
          and conversation.type = 'support'
          and conversation.counterparty_type = 'customer'
          and (
            conversation.created_by = p_user_id
            or public.messaging_context_customer_user_id(
              conversation.context_type,
              conversation.context_id,
              conversation.tenant_id
            ) = p_user_id
            or exists (
              select 1
              from public.conversation_contexts context_link
              where context_link.conversation_id = conversation.id
                and context_link.tenant_id = conversation.tenant_id
                and public.messaging_context_customer_user_id(
                  context_link.context_type,
                  context_link.context_id,
                  context_link.tenant_id
                ) = p_user_id
            )
            or exists (
              select 1
              from public.whatsapp_conversation_bindings binding
              join public.customers bound_customer
                on bound_customer.id = binding.customer_id
               and bound_customer.tenant_id = binding.tenant_id
               and coalesce(bound_customer.is_active, true)
              where binding.conversation_id = conversation.id
                and binding.tenant_id = conversation.tenant_id
                and bound_customer.auth_user_id = p_user_id
            )
          )
      )
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.messaging_attachment_storage_can_read(p_bucket text, p_path text)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
begin
  return (
    select auth.uid() is not null
      and p_bucket = 'chat-attachments'
      and exists (
        select 1
        from public.messaging_attachments attachment
        join public.conversations conversation
          on conversation.id = attachment.conversation_id
         and conversation.tenant_id = attachment.tenant_id
        where attachment.storage_bucket = p_bucket
          and attachment.storage_path in (
            p_path,
            case when p_path like '%.wav' then left(p_path, -4) end
          )
          and attachment.status = 'attached'
          and public.messaging_can_read_conversation_messages(
            attachment.conversation_id
          )
      )
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.messaging_can_add_participant(p_conversation_id uuid, p_user_id uuid, p_tenant_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
begin
  return (
    select auth.uid() is not null
      and exists (
        select 1
        from public.conversations conversation
        where conversation.id = p_conversation_id
          and conversation.tenant_id = p_tenant_id
          and public.messaging_user_belongs_to_tenant(
            p_user_id,
            conversation.tenant_id
          )
          and (
            (
              conversation.type = 'internal'
              and public.messaging_is_staff_in_tenant(conversation.tenant_id)
              and exists (
                select 1
                from public.user_profiles target_staff
                where target_staff.user_id = p_user_id
                  and target_staff.tenant_id = conversation.tenant_id
                  and coalesce(target_staff.is_active, true)
              )
              and (
                conversation.created_by = auth.uid()
                or exists (
                  select 1
                  from public.conversation_participants actor_participant
                  where actor_participant.conversation_id = conversation.id
                    and actor_participant.user_id = auth.uid()
                    and actor_participant.tenant_id = conversation.tenant_id
                    and actor_participant.role = 'admin'
                )
              )
            )
            or (
              conversation.type = 'support'
              and conversation.counterparty_type = 'supplier'
              and public.messaging_is_staff_in_tenant(conversation.tenant_id)
              and exists (
                select 1
                from public.user_profiles target_staff
                where target_staff.user_id = p_user_id
                  and target_staff.tenant_id = conversation.tenant_id
                  and coalesce(target_staff.is_active, true)
              )
            )
            or (
              conversation.type = 'support'
              and conversation.counterparty_type = 'customer'
              and (
                (
                  public.messaging_is_staff_in_tenant(conversation.tenant_id)
                  and exists (
                    select 1
                    from public.user_profiles target_staff
                    where target_staff.user_id = p_user_id
                      and target_staff.tenant_id = conversation.tenant_id
                      and coalesce(target_staff.is_active, true)
                  )
                )
                or (
                  public.messaging_is_customer_counterparty(
                    conversation.id,
                    p_user_id,
                    conversation.tenant_id
                  )
                  and (
                    public.messaging_is_staff_in_tenant(conversation.tenant_id)
                    or (
                      p_user_id = auth.uid()
                      and conversation.created_by = auth.uid()
                      and public.messaging_is_customer_in_tenant(
                        conversation.tenant_id
                      )
                    )
                  )
                )
              )
            )
          )
      )
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.messaging_can_write_conversation(p_conversation_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
begin
  return (
    select auth.uid() is not null
      and exists (
        select 1
        from public.conversations conversation
        where conversation.id = p_conversation_id
          and conversation.status in ('pending', 'active')
          and public.messaging_can_read_conversation_messages(conversation.id)
      )
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.messaging_attachment_storage_can_insert(p_bucket text, p_path text)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
begin
  return (
    select auth.uid() is not null
      and p_bucket = 'chat-attachments'
      and exists (
        select 1
        from public.messaging_attachments attachment
        join public.conversations conversation
          on conversation.id = attachment.conversation_id
         and conversation.tenant_id = attachment.tenant_id
        where attachment.storage_bucket = p_bucket
          and attachment.storage_path = p_path
          and attachment.status = 'reserved'
          and attachment.created_by = auth.uid()
          and conversation.status in ('pending', 'active')
          and public.messaging_can_write_conversation(
            attachment.conversation_id
          )
      )
  );
end;
$function$;

do $check$
declare
  v_different integer;
begin
  select count(*) into v_different
    from pg_temp.messaging_answers() now
    full join answers_before before
      on before.conversation = now.conversation and before.account is not distinct from now.account
   where now.answers is distinct from before.answers;
  if v_different > 0 then
    raise exception 'R-133: % answers changed', v_different;
  end if;
  select count(*) into v_different
    from attributes_before b
    left join pg_proc p on p.oid = b.oid
   where (p.proowner, p.prosecdef, p.provolatile, p.proisstrict, p.procost, p.proparallel, p.proleakproof,
          p.proconfig, p.proacl, p.prorettype, p.proargtypes, p.proargnames, p.pronargdefaults)
         is distinct from
         (b.proowner, b.prosecdef, b.provolatile, b.proisstrict, b.procost, b.proparallel, b.proleakproof,
          b.proconfig, b.proacl, b.prorettype, b.proargtypes, b.proargnames, b.pronargdefaults);
  if v_different > 0 then
    raise exception 'R-133: % functions changed something besides their language', v_different;
  end if;
end;
$check$;

commit;
