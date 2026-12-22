-- Extend only the allowed types. Existing records (including NULL) stay intact.
-- A short exclusive lock covers the constraint swap and validation of ~590 rows.
-- Retry the same file on lock timeout. To narrow the list again first review
-- every use of the new codes, then restore the old check in a new migration.
begin;
set local lock_timeout = '2s';
set local statement_timeout = '8s';
do $extend$
declare
  previous text;
  codes text[] := array['road','mountain','mountain_hardtail','hybrid',
    'electric','bmx','folding','cruiser','gravel','paseo','other'];
  expected text;
begin
  lock table public.bikes in access exclusive mode;
  select pg_get_constraintdef(oid) into strict previous
    from pg_constraint
   where conrelid = 'public.bikes'::regclass and conname = 'bikes_bike_type_check'
     and contype = 'c' and convalidated;
  select 'CHECK ((bike_type = ANY (ARRAY[' ||
         string_agg(quote_literal(code) || '::text', ', ' order by n) || '])))'
    into expected from unnest(codes) with ordinality as u(code,n);
  if previous = expected then
    alter table public.bikes drop constraint bikes_bike_type_check,
      add constraint bikes_bike_type_check check (
        bike_type in ('road','mountain','mountain_hardtail','hybrid','electric',
                      'bmx','folding','cruiser','gravel','paseo','other','fixie','child')
      );
  elsif previous <> replace(expected, '])))', ', ''fixie''::text, ''child''::text])))') then
    raise exception 'Unexpected bikes_bike_type_check. Review the live types first.';
  end if;
end;
$extend$;
commit;
