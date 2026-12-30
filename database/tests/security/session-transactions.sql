-- Solo con psql -X -v disposable=on en una base desechable vacía. Deja datos confirmados.
-- Abrir una segunda conexión del propietario para la última comprobación.
\set ON_ERROR_STOP on
\if :{?disposable}
\else
    \set disposable off
\endif
\if :disposable
\else
    DO $$ BEGIN RAISE EXCEPTION 'Se requiere -v disposable=on en una base desechable'; END $$;
\endif
SET plpgsql.check_asserts = on;
DO $guard$
BEGIN
    IF current_database() IN ('nicole_db', 'postgres', 'template0', 'template1')
       OR EXISTS (SELECT FROM public.app_user) OR EXISTS (SELECT FROM public.company)
    THEN RAISE EXCEPTION 'Usar una base desechable recién instalada'; END IF;
END;
$guard$;
BEGIN;
\ir ../fixtures/platform-admin.sql
DO $initial$
DECLARE
    a record;
    b record;
    version_id uuid;
BEGIN
    SELECT * INTO STRICT a FROM public.register_company(
        '0995000007001', 'Origen', 'transaction@example.test', 'fixture', 'CEDULA', '1200000101', 'Eva', 'Sol');
    UPDATE public.app_user SET email_verified_at = clock_timestamp() WHERE user_id = a.user_id
        RETURNING credential_version INTO version_id;
    SELECT * INTO STRICT b FROM public.register_company_for_user(a.user_id, '0995000008001', 'Destino');
    PERFORM public.approve_company(sha256('platform-fixture'), a.company_id);
    PERFORM public.approve_company(sha256('platform-fixture'), b.company_id);
    ASSERT public.logout_session(sha256('platform-fixture'));
    ASSERT public.finish_login(a.user_id, version_id, true, sha256('initial')) = 'SELECT_PROFILE';
    ASSERT EXISTS (SELECT FROM public.open_session(sha256('initial'), a.company_id, a.profile_id, sha256('source')));
    ASSERT public.finish_login(a.user_id, version_id, true, sha256('second')) = 'SELECT_PROFILE';
END;
$initial$;
COMMIT;

BEGIN;
DO $rollback$
BEGIN
    ASSERT EXISTS (SELECT FROM public.list_session_profiles((SELECT user_id FROM public.app_user
        WHERE email = 'transaction@example.test')) p
        CROSS JOIN LATERAL public.open_session(sha256('second'), p.company_id, p.profile_id, sha256('undone')) s
        WHERE p.business_name = 'Destino');
END;
$rollback$;
ROLLBACK;

\connect -
SET plpgsql.check_asserts = on;
DO $switch$
DECLARE
    target record;
    cred record;
BEGIN
    SELECT * INTO STRICT cred FROM public.get_session_credentials(sha256('source'));
    ASSERT NOT EXISTS (SELECT FROM public.validate_session(sha256('undone')));
    ASSERT (SELECT used_at IS NULL AND revoked_at IS NULL FROM public.account_token WHERE token_hash = sha256('second'));
    SELECT * INTO STRICT target FROM public.list_session_profiles(cred.user_id) WHERE business_name = 'Destino';
    ASSERT public.switch_session(sha256('source'), sha256('destination'), target.company_id, target.profile_id,
        cred.credential_version, true, sha256('switch')) = 'COMPANY';
END;
$switch$;

\connect -
SET plpgsql.check_asserts = on;
DO $reject$
DECLARE
    target record;
    cred record;
BEGIN
    ASSERT (SELECT business_name = 'Destino' FROM public.get_session_context(sha256('destination')));
    ASSERT NOT EXISTS (SELECT FROM public.validate_session(sha256('source')));
    ASSERT (SELECT count(DISTINCT expires_at) FROM public.user_session WHERE session_scope = 'COMPANY') = 1;
    SELECT * INTO STRICT cred FROM public.get_session_credentials(sha256('destination'));
    SELECT * INTO STRICT target FROM public.list_session_profiles(cred.user_id) WHERE business_name = 'Origen';
    UPDATE public.user_profile SET status = 'I' WHERE profile_id = target.profile_id;
    ASSERT public.switch_session(sha256('destination'), sha256('unavailable'), target.company_id, target.profile_id,
        cred.credential_version, true, sha256('rejected')) = 'CONTEXT_UNAVAILABLE';
    UPDATE public.user_profile SET status = 'A' WHERE profile_id = target.profile_id;
    ASSERT public.switch_session(sha256('destination'), sha256('wrong'), target.company_id, target.profile_id,
        cred.credential_version, false) = 'DENIED';
END;
$reject$;

\connect -
SET plpgsql.check_asserts = on;
DO $lock$
DECLARE
    target record;
    cred record;
BEGIN
    SELECT * INTO STRICT cred FROM public.get_session_credentials(sha256('destination'));
    SELECT * INTO STRICT target FROM public.list_session_profiles(cred.user_id) WHERE business_name = 'Origen';
    ASSERT (SELECT failed_login_attempts FROM public.app_user WHERE email = 'transaction@example.test') = 1;
    ASSERT (SELECT count(*) FROM public.user_security_audit WHERE operation_code = 'LOGIN_FAILED') = 1;
    ASSERT NOT EXISTS (SELECT FROM public.open_session(sha256('rejected'), target.company_id, target.profile_id, sha256('retry')));
    FOR i IN 2..5 LOOP
        ASSERT public.switch_session(sha256('destination'), sha256('wrong'), target.company_id, target.profile_id,
            cred.credential_version, false) = 'DENIED';
    END LOOP;
END;
$lock$;

\connect -
SET plpgsql.check_asserts = on;
DO $check$
BEGIN
    ASSERT (SELECT failed_login_attempts = 5 AND locked_until > clock_timestamp() FROM public.app_user
        WHERE email = 'transaction@example.test');
    ASSERT (SELECT count(*) FROM public.user_security_audit WHERE operation_code = 'LOGIN_FAILED') = 5;
    ASSERT (SELECT count(*) FROM public.user_security_audit WHERE operation_code = 'TEMPORARY_LOCK') = 1;
    ASSERT NOT EXISTS (SELECT FROM public.get_session_credentials(sha256('destination')));
    UPDATE public.app_user SET locked_until = clock_timestamp() - interval '1 second' WHERE email = 'transaction@example.test';
END;
$check$;

-- Simular la comparación del backend sin transacción. Desde otra conexión, ejecutar
-- BEGIN; SELECT public.logout_session(sha256('destination')); y confirmar al quedar el cambio en espera.
SELECT credential_version AS version, p.company_id AS company, p.profile_id AS profile
FROM public.get_session_credentials(sha256('destination')) c
CROSS JOIN LATERAL public.list_session_profiles(c.user_id) p WHERE p.business_name = 'Origen'
\gset
\echo 'Cierre concurrente'
\prompt 'Inicie el cierre en otra conexión, pulse Intro aquí y confirme allí. ' ready
SELECT public.switch_session(sha256('destination'), sha256('late'), :'company', :'profile',
    :'version', true, sha256('late-proof')) = 'SESSION_INVALID' AS rejected
\gset
\if :rejected
\else
    DO $$ BEGIN RAISE EXCEPTION 'Se aceptó un cambio después del cierre'; END $$;
\endif
\connect -
SET plpgsql.check_asserts = on;
DO $final$
BEGIN
    ASSERT NOT EXISTS (SELECT FROM public.user_session WHERE revoked_at IS NULL);
    ASSERT NOT EXISTS (SELECT FROM public.account_token WHERE token_hash = sha256('late-proof'));
    ASSERT (SELECT count(*) FROM public.user_security_audit WHERE operation_code = 'LOGOUT'
            AND user_id = (SELECT user_id FROM public.app_user WHERE email = 'transaction@example.test')) = 1;
    ASSERT (SELECT count(*) FROM public.user_security_audit WHERE operation_code = 'CONTEXT_CHANGED') = 1;
END;
$final$;
