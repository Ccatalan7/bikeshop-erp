select 1 / (case when not exists (select 1 from public.products where name ~ E'[\n\r\t]') then 1 else 0 end) as sin_saltos;
select 1 / (case when exists (select 1 from pg_trigger where tgrelid = 'public.products'::regclass and tgname = 'trg_products_name_one_line' and tgenabled = 'O') then 1 else 0 end) as con_guardia;
