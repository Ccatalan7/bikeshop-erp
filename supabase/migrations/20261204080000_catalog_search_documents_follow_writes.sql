-- 20261204080000: the search documents are rebuilt from what the writes
-- noted, not from comparing the whole catalog every minute.
--
-- 2026-12-04, owner, on the database running out of memory: «si las weas
-- están mal hechas desde la raíz, hay que arreglarlas desde la raíz». The
-- every-minute job (20261025040000) found what to rebuild by fingerprinting
-- every listed product against its document: 1,530 products and 1,637
-- documents read on each run to learn, almost every time, that nothing had
-- changed. Measured that day, 605 runs since the restart: 76 ms and 2,220
-- blocks each, 2.5 % of all the time the database worked, and because
-- pg_cron opens a new connection per run each one also loaded the 102-column
-- products table into a cold session.
--
-- Who knows a document is out of date is the write that changed what it
-- reads, so the write says it:
--   1. catalog_search_documents_pending: one row per «this product's document
--      must be rebuilt». No uniqueness on purpose: a writer only ever appends,
--      so it never waits for the job (with a unique key the spec-sheet save
--      and the job would each hold a row the other one needs: the save the
--      document it forgot, the job the note it took).
--   2. products notes a row when a listed product is created, becomes listed,
--      or the fields its document reads change. The fingerprint
--      (catalog_search_source_md5_v1) stays the only definition of «the
--      fields a document reads»: the trigger compares it before and after.
--   3. A document that is forgotten is noted too (after delete on the
--      documents themselves), so every path that already forgot one — a spec
--      fact, an option value, the vocabulary, a template, a migration that
--      deletes the rows — is covered without changing it.
--   4. catalog_search_documents_refresh_v1, every minute, takes the notes and
--      rebuilds those documents. With no notes it reads one empty table.
--
-- Defense, named as such: catalog_search_documents_reconcile_v1 is the old
-- comparison of everything (missing, old version, other fingerprint, older
-- than p_max_age). It runs once a night and rebuilds every listed document:
-- it covers a write made with triggers off (a restore) and a change to how a
-- document is built that forgot to raise the version. Until it runs such a
-- document is computed at search time, as always: slower, never wrong.
-- Before, the daily rebuild happened 24 h after the last time everything was
-- forgotten, at whatever hour that was.
--
-- Recovery: re-create catalog_search_documents_refresh_v1 from 20261028020000
-- and drop the two triggers; the pending table can stay.
-- Locks: CREATE TRIGGER takes SHARE ROW EXCLUSIVE on products and on
-- catalog_search_documents for an instant.

begin;
set local lock_timeout = '5s';
set local statement_timeout = '120s';

create table if not exists public.catalog_search_documents_pending (
  id bigint generated always as identity primary key,
  tenant_id uuid not null,
  product_id uuid not null,
  noted_at timestamptz not null default now()
);

comment on table public.catalog_search_documents_pending is
  'Productos cuyo documento de búsqueda hay que rehacer, anotados por la escritura que lo dejó viejo (20261204080000). Sin llave única a propósito: quien escribe sólo agrega y nunca espera a la tarea. La tarea de cada minuto las toma y las borra.';

alter table public.catalog_search_documents_pending enable row level security;
revoke all on table public.catalog_search_documents_pending from public, anon, authenticated;

-- Which products have a document: the ones the store can list. One
-- definition for the trigger, the every-minute pass and the nightly one.
create or replace function public.catalog_search_document_wanted_internal_v1(p public.products)
returns boolean
language sql
immutable
as $wanted$
  select p.is_active = true
     and coalesce(p.is_published, false) = true
     and coalesce(p.show_on_website, false) = true
$wanted$;

revoke all on function public.catalog_search_document_wanted_internal_v1(public.products)
  from public, anon, authenticated;
comment on function public.catalog_search_document_wanted_internal_v1(public.products) is
  'Si un producto lleva documento de búsqueda: activo, publicado y visible en la web. Una sola definición para el disparador y las dos pasadas (20261204080000).';

-- Storing documents, for both passes.
create or replace function public.catalog_search_documents_build_internal_v1(
  p_tenant_id uuid,
  p_product_ids uuid[]
)
returns integer
language plpgsql
security definer
set search_path = public
as $build$
declare
  v_count integer;
begin
  insert into public.catalog_search_documents (
    tenant_id, product_id, version, source_md5, name_n, sku_n, barcode_n,
    gtin_n, category_n, brand_n, model_n, manufacturer_n,
    manufacturer_sku_n, description_n, spec_n, alias_head_n, alias_type_n,
    head_names, type_names, own_parts, alias_n, measures, built_at
  )
  select p_tenant_id, c.product_id, 1, c.source_md5, c.name_n, c.sku_n,
    c.barcode_n, c.gtin_n, c.category_n, c.brand_n, c.model_n,
    c.manufacturer_n, c.manufacturer_sku_n, c.description_n, c.spec_n,
    c.alias_head_n, c.alias_type_n, c.head_names, c.type_names,
    c.own_parts, c.alias_n, c.measures, now()
  from public.catalog_search_documents_compute_internal_v1(p_tenant_id, p_product_ids) c
  on conflict (tenant_id, product_id) do update set
    version = excluded.version,
    source_md5 = excluded.source_md5,
    name_n = excluded.name_n,
    sku_n = excluded.sku_n,
    barcode_n = excluded.barcode_n,
    gtin_n = excluded.gtin_n,
    category_n = excluded.category_n,
    brand_n = excluded.brand_n,
    model_n = excluded.model_n,
    manufacturer_n = excluded.manufacturer_n,
    manufacturer_sku_n = excluded.manufacturer_sku_n,
    description_n = excluded.description_n,
    spec_n = excluded.spec_n,
    alias_head_n = excluded.alias_head_n,
    alias_type_n = excluded.alias_type_n,
    head_names = excluded.head_names,
    type_names = excluded.type_names,
    own_parts = excluded.own_parts,
    alias_n = excluded.alias_n,
    measures = excluded.measures,
    built_at = excluded.built_at;
  get diagnostics v_count = row_count;
  return v_count;
end;
$build$;

revoke all on function public.catalog_search_documents_build_internal_v1(uuid, uuid[])
  from public, anon, authenticated;
comment on function public.catalog_search_documents_build_internal_v1(uuid, uuid[]) is
  'Guarda el documento de búsqueda de los productos dados. Lo usan la pasada de cada minuto y la de cada noche (20261204080000).';

-- A product notes its own change.
create or replace function public.catalog_search_documents_note_product_internal_v1()
returns trigger
language plpgsql
security definer
set search_path = public
as $note$
begin
  if not public.catalog_search_document_wanted_internal_v1(new) then
    return null;
  end if;
  if tg_op = 'UPDATE'
     and public.catalog_search_document_wanted_internal_v1(old)
     and public.catalog_search_source_md5_v1(old) = public.catalog_search_source_md5_v1(new) then
    return null;
  end if;
  insert into public.catalog_search_documents_pending (tenant_id, product_id)
  values (new.tenant_id, new.id);
  return null;
end;
$note$;

revoke all on function public.catalog_search_documents_note_product_internal_v1()
  from public, anon, authenticated;
comment on function public.catalog_search_documents_note_product_internal_v1() is
  'Anota que el documento de búsqueda de un producto hay que rehacerlo: cuando se crea listado, pasa a estar listado o cambia lo que el documento lee (su huella). Un cambio de stock o de precio no anota nada (20261204080000).';

drop trigger if exists catalog_search_documents_note on public.products;
create trigger catalog_search_documents_note
  after insert or update on public.products
  for each row execute function public.catalog_search_documents_note_product_internal_v1();

-- A forgotten document is wanted again.
create or replace function public.catalog_search_documents_note_forgotten_internal_v1()
returns trigger
language plpgsql
security definer
set search_path = public
as $forgotten$
begin
  insert into public.catalog_search_documents_pending (tenant_id, product_id)
  select gone.tenant_id, gone.product_id from gone;
  return null;
end;
$forgotten$;

revoke all on function public.catalog_search_documents_note_forgotten_internal_v1()
  from public, anon, authenticated;
comment on function public.catalog_search_documents_note_forgotten_internal_v1() is
  'Anota los productos cuyo documento de búsqueda se borró, lo borre quien lo borre: un dato de la ficha, el vocabulario, una plantilla o una migración (20261204080000).';

drop trigger if exists catalog_search_documents_note_forgotten on public.catalog_search_documents;
create trigger catalog_search_documents_note_forgotten
  after delete on public.catalog_search_documents
  referencing old table as gone
  for each statement execute function public.catalog_search_documents_note_forgotten_internal_v1();

-- Every minute: only what was noted. A note is rebuilt whatever its document
-- says (a spec fact does not change the fingerprint), unless the product is
-- no longer listed or no longer exists. More than p_limit products of one
-- shop wait for the next run, as before.
--
-- pg_cron runs each job in a new connection, which pays for every table and
-- operator a statement names before reading a single row (measured on the
-- copy of production's shape: 12 blocks for an empty function, 151 to ask
-- whether one small table has rows, 365 to plan the taking below, 1,114 for
-- the old comparison). So the pass first asks only whether there is a note;
-- plpgsql plans a statement when it first runs it, so the rest costs nothing
-- on a minute with no notes.
create or replace function public.catalog_search_documents_refresh_v1(p_limit integer default 2000)
returns integer
language plpgsql
security definer
set search_path = public
as $refresh$
declare
  v_limit integer := greatest(coalesce(p_limit, 2000), 1);
  v_tenant uuid;
  v_noted uuid[];
  v_ids uuid[];
  v_total integer := 0;
begin
  if not exists (select 1 from public.catalog_search_documents_pending) then
    return 0;
  end if;

  for v_tenant, v_noted in
    with taken as (
      delete from public.catalog_search_documents_pending pending
      returning pending.tenant_id, pending.product_id
    )
    select taken.tenant_id, array_agg(distinct taken.product_id)
      from taken
     group by taken.tenant_id
  loop
    select coalesce(array_agg(p.id order by p.id), '{}'::uuid[])
      into v_ids
      from public.products p
     where p.tenant_id = v_tenant
       and p.id = any (v_noted)
       and public.catalog_search_document_wanted_internal_v1(p);
    continue when cardinality(v_ids) = 0;
    if cardinality(v_ids) > v_limit then
      insert into public.catalog_search_documents_pending (tenant_id, product_id)
      select v_tenant, later.product_id
        from unnest(v_ids[v_limit + 1:]) as later(product_id);
      v_ids := v_ids[1:v_limit];
    end if;
    v_total := v_total + public.catalog_search_documents_build_internal_v1(v_tenant, v_ids);
    perform public.catalog_search_words_rebuild_v1(v_tenant);
  end loop;
  return v_total;
end;
$refresh$;

revoke all on function public.catalog_search_documents_refresh_v1(integer) from public, anon, authenticated;
comment on function public.catalog_search_documents_refresh_v1(integer) is
  'Cada minuto: rehace el documento de búsqueda de los productos que una escritura anotó (catalog_search_documents_pending) y nada más. Sin anotaciones lee una tabla vacía. Desde 20261204080000; antes comparaba todo el catálogo en cada pasada.';

-- Every night, as a defense: the comparison of everything, as the
-- every-minute job did it until today.
create or replace function public.catalog_search_documents_reconcile_v1(
  p_limit integer default 2000,
  p_max_age interval default interval '1 day'
)
returns integer
language plpgsql
security definer
set search_path = public
as $reconcile$
declare
  v_tenant uuid;
  v_ids uuid[];
  v_total integer := 0;
begin
  for v_tenant, v_ids in
    select p.tenant_id,
      (array_agg(p.id order by p.id))[1:greatest(coalesce(p_limit, 2000), 1)]
    from public.products p
    left join public.catalog_search_documents d
      on d.tenant_id = p.tenant_id
     and d.product_id = p.id
    where public.catalog_search_document_wanted_internal_v1(p)
      and (
        d.product_id is null
        or d.version <> 1
        or d.source_md5 <> public.catalog_search_source_md5_v1(p)
        or d.built_at < now() - coalesce(p_max_age, interval '1 day')
      )
    group by p.tenant_id
  loop
    v_total := v_total + public.catalog_search_documents_build_internal_v1(v_tenant, v_ids);
    perform public.catalog_search_words_rebuild_v1(v_tenant);
  end loop;
  for v_tenant in
    select distinct d.tenant_id
    from public.catalog_search_documents d
    where not exists (
      select 1 from public.catalog_search_words w where w.tenant_id = d.tenant_id
    )
  loop
    perform public.catalog_search_words_rebuild_v1(v_tenant);
  end loop;
  return v_total;
end;
$reconcile$;

revoke all on function public.catalog_search_documents_reconcile_v1(integer, interval)
  from public, anon, authenticated;
comment on function public.catalog_search_documents_reconcile_v1(integer, interval) is
  'Defensa de cada noche: compara todos los productos listados con su documento de búsqueda (falta, versión vieja, otra huella, más viejo que p_max_age) y rehace esos. Cubre lo que ninguna escritura anotó: una restauración con los disparadores apagados o un cambio en cómo se arma el documento. Hasta 20261204080000 esto corría cada minuto.';

-- 07:23 UTC is 04:23 in Chile in summer and 03:23 in winter.
do $schedule$
begin
  if to_regclass('cron.job') is not null then
    perform cron.unschedule(jobid) from cron.job where jobname = 'catalog_search_documents_reconcile';
    perform cron.schedule('catalog_search_documents_reconcile', '23 7 * * *',
      $job$select public.catalog_search_documents_reconcile_v1(2000, interval '1 hour');$job$);
  end if;
end
$schedule$;

commit;
