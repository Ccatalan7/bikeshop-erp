-- Vuelta atrás de 20261219050000_messaging_permissions_keep_their_plans.sql: las 18 preguntas en `language sql`.
begin;
set local lock_timeout = '5s';

CREATE OR REPLACE FUNCTION public.messaging_attachment_storage_can_delete(p_bucket text, p_path text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  select auth.uid() is not null
    and p_bucket = 'chat-attachments'
    and exists (
      select 1
      from public.messaging_attachments attachment
      where attachment.storage_bucket = p_bucket
        and attachment.storage_path = p_path
        and attachment.status in ('failed', 'quarantined')
        and attachment.created_by = auth.uid()
    );
$function$;

CREATE OR REPLACE FUNCTION public.messaging_context_belongs_to_tenant(p_context_type text, p_context_id uuid, p_tenant_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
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
  end;
$function$;

CREATE OR REPLACE FUNCTION public.messaging_context_customer_id(p_context_type text, p_context_id uuid, p_tenant_id uuid)
 RETURNS uuid
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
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
  end;
$function$;

CREATE OR REPLACE FUNCTION public.messaging_context_entity_exists_any_tenant(p_context_type text, p_context_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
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
  end;
$function$;

CREATE OR REPLACE FUNCTION public.messaging_is_customer_in_tenant(p_tenant_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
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
$function$;

CREATE OR REPLACE FUNCTION public.messaging_is_staff_in_tenant(p_tenant_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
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
$function$;

CREATE OR REPLACE FUNCTION public.messaging_user_belongs_to_tenant(p_user_id uuid, p_tenant_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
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
$function$;

CREATE OR REPLACE FUNCTION public.messaging_can_manage_conversation(p_conversation_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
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
$function$;

CREATE OR REPLACE FUNCTION public.messaging_context_customer_user_id(p_context_type text, p_context_id uuid, p_tenant_id uuid)
 RETURNS uuid
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  select customer.auth_user_id
  from public.customers customer
  where customer.id = public.messaging_context_customer_id(
      p_context_type,
      p_context_id,
      p_tenant_id
    )
    and customer.tenant_id = p_tenant_id
    and coalesce(customer.is_active, true);
$function$;

CREATE OR REPLACE FUNCTION public.messaging_customer_can_reference_context(p_context_type text, p_context_id uuid, p_tenant_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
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
    end;
$function$;

CREATE OR REPLACE FUNCTION public.messaging_is_conversation_participant(p_conversation_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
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
$function$;

CREATE OR REPLACE FUNCTION public.messaging_can_access_conversation(p_conversation_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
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
$function$;

CREATE OR REPLACE FUNCTION public.messaging_can_read_conversation_messages(p_conversation_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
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
$function$;

CREATE OR REPLACE FUNCTION public.messaging_is_customer_counterparty(p_conversation_id uuid, p_user_id uuid, p_tenant_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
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
    );
$function$;

CREATE OR REPLACE FUNCTION public.messaging_attachment_storage_can_read(p_bucket text, p_path text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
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
    );
$function$;

CREATE OR REPLACE FUNCTION public.messaging_can_add_participant(p_conversation_id uuid, p_user_id uuid, p_tenant_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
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
    );
$function$;

CREATE OR REPLACE FUNCTION public.messaging_can_write_conversation(p_conversation_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  select auth.uid() is not null
    and exists (
      select 1
      from public.conversations conversation
      where conversation.id = p_conversation_id
        and conversation.status in ('pending', 'active')
        and public.messaging_can_read_conversation_messages(conversation.id)
    );
$function$;

CREATE OR REPLACE FUNCTION public.messaging_attachment_storage_can_insert(p_bucket text, p_path text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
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
    );
$function$;

commit;
