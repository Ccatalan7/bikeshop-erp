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

-- A template says what each field is for in form_contract.roles, and no shared
-- field is mandatory: a missing answer never blocks a save (R-34, 2026-12-07).
-- Since 20261223520000 a sheet is short: what decides the fit is `primary`, the
-- rest is `measurement`, and a field that is no longer asked is not in it.
select is(
  (select form_contract #>> '{roles,chain_speeds}' from public.spec_templates
    where tenant_id is null and key = 'chain'),
  'primary',
  'chain template asks chain_speeds'
);

select is(
  (select form_contract #>> '{roles,cassette_spline_standard}' from public.spec_templates
    where tenant_id is null and key = 'cassette'),
  'primary',
  'cassette template asks the exact freehub spline'
);

select is(
  (select form_contract #>> '{roles,spindle_interface}' from public.spec_templates
    where tenant_id is null and key = 'bottom_bracket'),
  'primary',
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
