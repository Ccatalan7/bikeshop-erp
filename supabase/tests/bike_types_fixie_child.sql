-- Reuse the real CHECK without a customer, trigger or workshop write.
begin;
select plan(3);
create temporary table bike_type_probe (bike_type text);
do $probe$
begin
  execute 'alter table bike_type_probe add constraint accepted_type ' ||
    (select pg_get_constraintdef(oid) from pg_constraint
     where conrelid='public.bikes'::regclass and conname='bikes_bike_type_check');
end;
$probe$;
select lives_ok($$insert into bike_type_probe values ('fixie'),('child')$$,
  'Fixie e Infantil');
select lives_ok($$insert into bike_type_probe values (null),('road'),('mountain'),
  ('mountain_hardtail'),('hybrid'),('electric'),('bmx'),('folding'),
  ('cruiser'),('gravel'),('paseo'),('other')$$, 'Existing codes and missing type');
select throws_ok($$insert into bike_type_probe values ('unknown_type')$$,
  '23514', null, 'Unknown codes remain invalid');
select * from finish();
rollback;
