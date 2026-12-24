-- Lo principal es lo que de verdad decide (2026-12-23).
--
-- Con las fichas ya leídas se vio qué pedían de más. Para qué frenos va una pastilla lo dice su forma; el
-- ángulo de un tee, la base de una válvula o el talón de un neumático no deciden si calza. Pasan a «Otros
-- datos»: se muestran si están y no se piden. Y el núcleo se le pedía también a una maza delantera.

begin;

set local lock_timeout = '3s';
set local statement_timeout = '1min';

create temporary table optional_now (family text, field text) on commit drop;
insert into optional_now values
  ('brake_pad', 'fits_models'), ('chain_link', 'fits_models'), ('derailleur_pulley', 'fits_models'), ('derailleur_pulley', 'pulley_width_mm'),
  ('handlebar', 'bar_rise_mm'), ('hydraulic_fitting', 'brake_fitting_oem_code'), ('rotor', 'rotor_wear_limit_mm'), ('saddle', 'saddle_rail_geometry'),
  ('stem', 'stem_angle_deg'), ('tire', 'tire_bead_type'), ('tubeless_valve', 'valve_base_shape'), ('bottom_bracket_cup', 'bearing_included'),
  ('bearing', 'bearing_application');

do $contract$
declare
  sheet record;
  one record;
  c jsonb;
begin
  if exists (select from optional_now o where not exists (select from public.spec_templates t join public.spec_template_fields tf on tf.template_id = t.id
      join public.spec_definitions d on d.id = tf.spec_definition_id where t.tenant_id is null and t.is_active and t.key = o.family and d.key = o.field and d.tenant_id is null)) then
    raise exception 'Un campo de la lista no está en su ficha';
  end if;
  for sheet in select id, key, form_contract from public.spec_templates where tenant_id is null and is_active
              and (key in (select family from optional_now) or key in ('hub', 'wheel')) loop
    c := sheet.form_contract;
    for one in select field from optional_now where family = sheet.key loop
      c := jsonb_set(c, array['roles', one.field], '"measurement"') #- array['required_when', one.field];
    end loop;
    if sheet.key in ('hub', 'wheel') and not c->'allowed_when'->'cassette_spline_standard' @? '$.rows[0][1]' then
      -- El núcleo cuelga del tipo de piñón, y el tipo de piñón, de que la rueda sea trasera.
      c := jsonb_set(c, '{allowed_when,cassette_spline_standard,rows,0}',
        (c#>'{allowed_when,cassette_spline_standard,rows,0}') || (c#>'{allowed_when,hub_drive_receiver_kind,rows,0}'));
      c := jsonb_set(c, '{required_when,cassette_spline_standard}', c#>'{allowed_when,cassette_spline_standard}');
    end if;
    if c is distinct from sheet.form_contract then
      update public.spec_templates set form_contract = c, updated_at = now() where id = sheet.id;
    end if;
  end loop;
end
$contract$;

update public.spec_template_fields tf set store_highlight = null
  from public.spec_templates t, public.spec_definitions d, optional_now o
 where t.id = tf.template_id and t.tenant_id is null and t.key = o.family and d.id = tf.spec_definition_id and d.key = o.field
   and tf.store_highlight is not null;

-- Los que quedan, numerados sin saltos.
update public.spec_template_fields tf set store_highlight = n.place
  from (select tf.template_id, tf.spec_definition_id, row_number() over (partition by tf.template_id order by tf.store_highlight, tf.sort_order) as place
          from public.spec_template_fields tf join public.spec_templates t on t.id = tf.template_id
         where t.tenant_id is null and t.key in (select family from optional_now) and tf.store_highlight is not null) n
 where n.template_id = tf.template_id and n.spec_definition_id = tf.spec_definition_id and tf.store_highlight is distinct from n.place;

commit;
