-- Lectura de 20261231590000: la corrección de una compra ingresada por paquete existe, nadie la llama desde
-- afuera, y un origen guardado sigue cerrado salvo para seguir la resolución que reemplazó a la suya.
select 1 / (case when to_regprocedure('private.correct_purchase_pack_v1(uuid, uuid, uuid, jsonb, text, text)') is not null
            then 1 else 0 end) as la_correccion_existe;
select 1 / (case when count(*) = 0 then 1 else 0 end) as nadie_la_llama_desde_afuera
  from pg_proc p
  cross join lateral aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a
 where p.oid = 'private.correct_purchase_pack_v1(uuid, uuid, uuid, jsonb, text, text)'::regprocedure
   and a.privilege_type = 'EXECUTE' and a.grantee <> p.proowner;
select 1 / (case when p.prosrc like '%current_one.revision_number > prior.revision_number%'
                  and p.prosrc like '%rows are append-only evidence%' and p.prosecdef
            then 1 else 0 end) as sigue_solo_a_la_que_la_reemplazo
  from pg_proc p where p.oid = 'public.guard_supplier_resolution_evidence_mutation()'::regprocedure;
select 1 / (case when count(*) = 5 then 1 else 0 end) as los_cinco_candados_puestos
  from pg_trigger t
 where t.tgfoid = 'public.guard_supplier_resolution_evidence_mutation()'::regprocedure and t.tgenabled = 'O';
