-- Read-back de 20261205110000_problem_report_from_whatsapp.
select 1 / (case when to_regprocedure(
    'private.problem_report_open_from_whatsapp_v1(uuid,uuid,text,text,text,text,integer)'
  ) is not null
  and not has_function_privilege('authenticated',
    'private.problem_report_open_from_whatsapp_v1(uuid,uuid,text,text,text,text,integer)', 'EXECUTE')
  and not has_function_privilege('anon',
    'private.problem_report_open_from_whatsapp_v1(uuid,uuid,text,text,text,text,integer)', 'EXECUTE')
  and not has_function_privilege('service_role',
    'private.problem_report_open_from_whatsapp_v1(uuid,uuid,text,text,text,text,integer)', 'EXECUTE')
then 1 else 0 end) as existe_y_solo_la_base_la_llama;
