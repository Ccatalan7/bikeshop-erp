-- Relectura de 20261222100000: lo que se le ofrece al asistente no lee fuera de `public`.
begin transaction read only;
do $$
declare v_outside text; v_offered integer;
begin
  select string_agg(distinct c.relname, ', ') into v_outside
    from pg_class c
    cross join lateral assistant_runtime.data_table_internal_v1(c.relname::text) offered
    join pg_rewrite r on r.ev_class = c.oid
    join pg_depend d on d.classid = 'pg_rewrite'::regclass and d.objid = r.oid and d.refclassid = 'pg_class'::regclass
    join pg_class source on source.oid = d.refobjid
   where c.relnamespace = 'public'::regnamespace and c.relkind = 'v'
     and source.relnamespace <> 'public'::regnamespace;
  if v_outside is not null then raise exception 'se ofrece y no se puede leer: %', v_outside; end if;

  select count(*) into v_offered
    from pg_class c cross join lateral assistant_runtime.data_table_internal_v1(c.relname::text) offered
   where c.relnamespace = 'public'::regnamespace and c.relkind in ('r', 'p', 'v');
  if v_offered <= 200 then raise exception 'se ofrecen sólo % tablas: se cerró de más', v_offered; end if;
  if (select count(*) from assistant_runtime.data_table_internal_v1('bike_model_reference_images')) <> 0 then
    raise exception 'la vista de imágenes de modelos se sigue ofreciendo';
  end if;
  if (select count(*) from assistant_runtime.data_table_internal_v1('purchase_invoice_lines')) <> 1 then
    raise exception 'las líneas de compra dejaron de ofrecerse';
  end if;
end $$;
commit;
