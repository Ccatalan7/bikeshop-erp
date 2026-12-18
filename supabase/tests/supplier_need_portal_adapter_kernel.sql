begin;

select no_plan();

select has_column(
  'public', 'supplier_portal_probes', 'need_search_adapter',
  'provider need-search behavior is durable configuration'
);
select col_type_is(
  'public', 'supplier_portal_probes', 'need_search_adapter', 'jsonb',
  'the versioned provider adapter is structured JSON'
);
select ok(
  exists (
    select 1
    from pg_constraint
    where conrelid = 'public.supplier_portal_probes'::regclass
      and conname = 'supplier_portal_probes_need_adapter_check'
  ),
  'malformed adapters are rejected by the database'
);
select ok(
  has_function_privilege(
    'authenticated',
    'public.record_supplier_need_portal_search_v1(uuid,uuid,text,text,text,jsonb,jsonb,jsonb,bigint,bigint,uuid,text,text)',
    'execute'
  ),
  'the ERP writes need evidence only through the guarded command'
);
select ok(
  not has_table_privilege(
    'authenticated', 'public.supplier_need_portal_searches', 'insert'
  ),
  'clients still cannot bypass the guarded need-search command'
);

-- **La firma de 7 argumentos es un aviso, no un comando** (2026-08-30,
-- `20260830080000`). La app instalada antes de ese día todavía la llama: recibe
-- `client_upgrade_required` y no se guarda nada, sea quien sea el que llama. El
-- rechazo sin taller vive en el comando de 13 argumentos y lo prueba
-- `supplier_need_portal_search.sql`. Esta prueba esperaba hasta el 2026-12-18
-- que el aviso rechazara con 42501: quedó vieja cuando la firma pasó a aviso.
select is(
  public.record_supplier_need_portal_search_v1(
    '99010000-0000-4000-8000-000000000001',
    '99010000-0000-4000-8000-000000000002',
    'eje sellado', 'completed',
    'https://proveedor.example/catalogo?token=privado',
    '[]'::jsonb, '{}'::jsonb
  ) ->> 'status',
  'client_upgrade_required',
  'the installed app''s old signature answers that it must be updated'
);
select ok(
  not exists (
    select 1
    from public.supplier_need_portal_searches search
    where search.supply_need_id = '99010000-0000-4000-8000-000000000002'
  ),
  'the old signature records no evidence for anyone'
);
select ok(
  not (
    select p.prosecdef
    from pg_proc p
    where p.oid = 'public.record_supplier_need_portal_search_v1(uuid,uuid,text,text,text,jsonb,jsonb)'::regprocedure
  ),
  'the old signature runs with the caller''s rights, not the owner''s'
);

select * from finish();
rollback;
