-- Lectura después de aplicar 20270101220000_who_receives_what_aliexpress_sends.sql.
select 1/(case when not exists (
    select 1 from unnest(array['authenticated', 'anon']) role_name, unnest(array[
      'public.chilean_tax_id_internal(text)',
      'public.save_aliexpress_receiver_internal(uuid,text,text,text)',
      'public.get_aliexpress_receiver(uuid)']) signature
     where has_function_privilege(role_name, signature, 'execute'))
  and has_function_privilege('service_role', 'public.get_aliexpress_receiver(uuid)', 'execute')
  and not has_function_privilege('service_role', 'public.save_aliexpress_receiver_internal(uuid,text,text,text)', 'execute')
  then 1 else 0 end) as solo_el_servidor;
select 1/(case when public.chilean_tax_id_internal('11.111.111-1') = '11111111-1'
  and public.chilean_tax_id_internal('11.111.111-2') is null
  and public.chilean_tax_id_internal('') is null then 1 else 0 end) as revisa_el_digito;
