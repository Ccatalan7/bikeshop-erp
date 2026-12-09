begin;

select plan(10);

select has_table('public', 'spec_definitions', 'spec_definitions table exists');
select has_table('public', 'spec_templates', 'spec_templates table exists');
select has_table('public', 'spec_template_fields', 'spec_template_fields table exists');
select has_table('public', 'category_tech_mappings', 'category_tech_mappings table exists');

select ok(
  (
    select count(*)
    from public.spec_templates
    where tenant_id is null
      and key in (
        'chain',
        'chain_link',
        'cassette',
        'freewheel',
        'fixed_cog',
        'rear_derailleur',
        'front_derailleur',
        'shifter',
        'derailleur_hanger',
        'derailleur_pulley',
        'bottom_bracket',
        'bottom_bracket_axle',
        'bottom_bracket_cup',
        'bottom_bracket_bearing',
        'crankset',
        'crank_arm',
        'chainring',
        'chain_guide',
        'cassette_spacer',
        'drivetrain_kit'
      )
  ) = 20,
  'all first-wave drivetrain system templates exist'
);

select ok(
  exists(
    select 1
    from public.spec_definitions
    where tenant_id is null
      and key = 'drivetrain_speeds'
      and data_type = 'multi_select'
      and is_compatibility_relevant
  ),
  'drivetrain_speeds is a compatibility-relevant multi-select'
);

-- Since the spec contract (20260906070000) a template says what each field is
-- for in form_contract.roles, and no shared field is mandatory: none of the
-- 1399 shared fields in production is (2026-12-07), so a missing answer never
-- blocks a save. The bottom bracket answers with its compatibility axes since
-- 20260820220000, which retired bottom_bracket_family. R-34, 2026-12-07.
select is(
  (select form_contract #>> '{roles,chain_speeds}' from public.spec_templates
    where tenant_id is null and key = 'chain'),
  'measurement',
  'chain template measures chain_speeds'
);

select is(
  (select form_contract #>> '{roles,freehub_type}' from public.spec_templates
    where tenant_id is null and key = 'cassette'),
  'legacy',
  'cassette template keeps freehub_type readable as a retired answer'
);

select is(
  (select form_contract #>> '{roles,spindle_interface}' from public.spec_templates
    where tenant_id is null and key = 'bottom_bracket'),
  'measurement',
  'bottom_bracket template answers with its spindle interface axis'
);

select is(
  (select form_contract #>> '{roles,shifter_position}' from public.spec_templates
    where tenant_id is null and key = 'shifter'),
  'primary',
  'shifter template keeps shifter_position as a primary answer'
);

select * from finish();

rollback;
