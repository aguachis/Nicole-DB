-- psql. SOLO sobre una copia desechable del esquema anterior con sus semillas y funciones.
-- A diferencia de las otras pruebas, este archivo confirma la migración y conserva sus datos.
\set ON_ERROR_STOP on
SET plpgsql.check_asserts = on;
CREATE TEMP TABLE legacy_company AS SELECT * FROM public.register_company(
    'migration-test','Empresa anterior','migration@example.test','fixture-hash',
    'CEDULA','1300000001','Luis','Díaz');
SELECT * FROM legacy_company \gset old_
SELECT * FROM public.create_user(:'old_user_id', :'old_company_id', :'old_profile_id', :'old_profile_id',
    'blocked@example.test','fixture-hash','CEDULA','1300000002','Eva','Luz') \gset staff_
UPDATE public.app_user SET is_blocked = true WHERE user_id = :'staff_user_id';
CREATE TEMP TABLE accounts_before AS SELECT user_id, company_id, created_at, created_by FROM public.app_user;
CREATE TEMP TABLE audit_before AS TABLE public.user_profile_audit;
CREATE TEMP TABLE profiles_before AS TABLE public.user_profile;
CREATE TEMP TABLE grants_before AS TABLE public.profile_permission;

\ir ../migrations/01-corporate-structure.sql

DO $test$
DECLARE
    original record;
BEGIN
    SELECT * INTO STRICT original FROM legacy_company;
    ASSERT NOT EXISTS (SELECT FROM information_schema.columns
        WHERE table_schema='public' AND table_name='app_user' AND column_name='company_id');
    ASSERT (SELECT count(*) FROM accounts_before) = (SELECT count(*) FROM public.user_company);
    ASSERT NOT EXISTS (SELECT * FROM accounts_before EXCEPT
        SELECT user_id, company_id, created_at, created_by FROM public.user_company);
    ASSERT NOT EXISTS (SELECT * FROM audit_before EXCEPT TABLE public.user_profile_audit);
    ASSERT NOT EXISTS (SELECT * FROM profiles_before EXCEPT TABLE public.user_profile);
    ASSERT NOT EXISTS (TABLE public.profile_permission EXCEPT TABLE grants_before);
    ASSERT NOT EXISTS (TABLE grants_before EXCEPT TABLE public.profile_permission);
    ASSERT public.has_effective_permission(original.user_id,original.company_id,original.profile_id,'client.create');
    ASSERT NOT public.has_effective_permission(original.user_id,original.company_id,original.profile_id,'company.access.assign');
    ASSERT NOT EXISTS (SELECT FROM public.app_user u CROSS JOIN LATERAL public.list_session_profiles(u.user_id)
        WHERE u.email = 'blocked@example.test');
END;
$test$;
