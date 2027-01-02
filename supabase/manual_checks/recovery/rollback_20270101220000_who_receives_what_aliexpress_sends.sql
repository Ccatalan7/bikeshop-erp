-- Deshace 20270101220000_who_receives_what_aliexpress_sends.sql.
begin;
delete from vault.secrets where name like 'aliexpress_receiver:%';
drop function if exists public.get_aliexpress_receiver(uuid);
drop function if exists public.save_aliexpress_receiver_internal(uuid, text, text, text);
drop function if exists public.chilean_tax_id_internal(text);
commit;
