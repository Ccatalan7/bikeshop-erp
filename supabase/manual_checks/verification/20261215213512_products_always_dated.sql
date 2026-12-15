-- Read-back de 20261215213512_products_always_dated: todo producto dice
-- cuándo cambió por última vez, también el que se crea por SQL o se restaura
-- de un respaldo viejo. Sólo lectura.

select count(*) as productos,
       count(*) filter (where updated_at is null) as sin_fecha,
       count(*) filter (where updated_at = created_at) as con_la_de_su_creacion
  from public.products;

select 1 / (case when not exists (
    select 1 from public.products where updated_at is null)
  then 1 else 0 end) as todos_con_fecha;

select 1 / (case when exists (
    select 1
      from pg_attribute a
      join pg_attrdef d on d.adrelid = a.attrelid and d.adnum = a.attnum
     where a.attrelid = 'public.products'::regclass
       and a.attname = 'updated_at'
       and a.attnotnull
       and pg_get_expr(d.adbin, d.adrelid) = 'now()')
  then 1 else 0 end) as la_columna_no_queda_vacia;

select 1 / (case when exists (
    select 1 from pg_trigger t
     where t.tgrelid = 'public.products'::regclass
       and t.tgname = 'trg_products_always_dated'
       and t.tgenabled = 'O')
    and not has_function_privilege('authenticated',
      'public.products_always_dated_v1()', 'EXECUTE')
  then 1 else 0 end) as una_fecha_vacia_se_llena_sola;
