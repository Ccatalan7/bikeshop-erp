-- Relectura de 20261224130000.
select 1 / (count(*) = 0)::integer as the_plain_copy_is_gone from information_schema.columns
 where table_schema = 'public' and table_name = 'suppliers' and column_name = 'portal_password';
select 1 / (count(*) = 0)::integer as nothing_copies_it_again from pg_trigger t
 where t.tgrelid = 'public.suppliers'::regclass and t.tgname like 'trg_supplier_legacy_portal_credential%';
select 1 / (count(*) = 0)::integer as nobody_names_the_column
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public' and p.prokind = 'f'
   and pg_get_functiondef(p.oid) ~ '(supplier|new|old)\.portal_password|portal_password = (null|p_secret|v_current_secret)';
select 1 / (count(*) >= 9)::integer as every_password_is_in_the_vault
  from public.supplier_credentials credential
  join vault.decrypted_secrets secret on secret.id = credential.vault_secret_id
 where credential.credential_kind = 'portal_password' and nullif(secret.decrypted_secret, '') is not null;
