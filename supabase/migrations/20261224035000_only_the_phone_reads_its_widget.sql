-- El widget del teléfono pide sus cifras sin sesión, con la llave de ese teléfono (20261223500000). Una sesión no
-- tiene para qué llamar esas dos funciones, y así ninguna función con permisos de dueño que lea la sesión queda al
-- alcance de `authenticated` (supabase/tests/auth_tenant_provisioning_hardening.sql).

begin;

set local lock_timeout = '3s';

revoke execute on function public.finance_widget_read_v1(text) from authenticated;
revoke execute on function public.finance_widget_unlink_v1(text) from authenticated;

commit;
