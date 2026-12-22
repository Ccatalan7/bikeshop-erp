-- SQL error if a prior type disappeared, the two additions are not in the
-- validated check, or an unclassified bicycle would have to take a default.
with required as (
  select 'CHECK ((bike_type = ANY (ARRAY[' ||
         string_agg(quote_literal(code) || '::text', ', ' order by n) || '])))' as definition
  from unnest(array['road','mountain','mountain_hardtail','hybrid','electric',
                    'bmx','folding','cruiser','gravel','paseo','other','fixie','child'])
       with ordinality as u(code,n)
)
select 1 / (exists (
  select 1 from pg_constraint c
  join pg_attribute a on a.attrelid = c.conrelid and a.attname = 'bike_type'
  cross join required r
  where c.conrelid = 'public.bikes'::regclass and c.conname = 'bikes_bike_type_check'
    and c.contype = 'c' and c.convalidated and not a.attnotnull and not a.atthasdef
    and pg_get_constraintdef(c.oid) = r.definition
))::int as bike_types_verified;
