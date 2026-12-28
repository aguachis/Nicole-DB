-- Simula la respuesta del verificador del backend con huellas ficticias. Ejecutar como propietario.
BEGIN;
SET LOCAL plpgsql.check_asserts = on;
CREATE FUNCTION pg_temp.fixture_hash(n integer) RETURNS bytea LANGUAGE sql IMMUTABLE
AS $$ SELECT decode(lpad(to_hex(n), 64, '0'), 'hex') $$;

DO $test$
DECLARE
    a record;
    b record;
    cred record;
    context_row record;
    blocked_until timestamptz;
    before_lock timestamptz;
    email_a constant text := 'login@example.test';
BEGIN
    SELECT * INTO STRICT a FROM public.register_company(
        '0995000000001','Empresa A',email_a,'fixture-1','CEDULA','1200000096','Ana','Paz');
    ASSERT NOT EXISTS (SELECT FROM public.get_login_credentials('absent@example.test'));
    ASSERT public.finish_login(NULL, NULL, false, NULL) = 'DENIED';
    ASSERT public.request_password_reset('absent@example.test', pg_temp.fixture_hash(1)) IS NULL;
    SELECT * INTO STRICT cred FROM public.get_login_credentials(' LOGIN@Example.Test ');
    ASSERT cred.user_id = a.user_id AND cred.password_hash = 'fixture-1';
    ASSERT public.finish_login(a.user_id, cred.credential_version, true, pg_temp.fixture_hash(2)) = 'VERIFY_EMAIL';
    ASSERT NOT EXISTS (SELECT FROM public.account_token WHERE user_id = a.user_id);
    ASSERT NOT EXISTS (SELECT FROM public.list_session_profiles(a.user_id));
    ASSERT NOT public.has_effective_permission(a.user_id, a.company_id, a.profile_id, 'company.read');
    BEGIN
        PERFORM public.register_company_for_user(a.user_id, '0995000001001', 'B');
        RAISE EXCEPTION 'Se admitió una empresa adicional sin verificar el correo';
    EXCEPTION WHEN SQLSTATE 'N3001' THEN NULL;
    END;

    ASSERT public.request_email_verification(email_a, pg_temp.fixture_hash(3)) = email_a;
    ASSERT public.request_email_verification(email_a, pg_temp.fixture_hash(4)) = email_a;
    ASSERT NOT public.verify_email(pg_temp.fixture_hash(3));
    ASSERT NOT public.reset_password(pg_temp.fixture_hash(4), 'otra');
    ASSERT public.verify_email(pg_temp.fixture_hash(4));
    ASSERT NOT public.verify_email(pg_temp.fixture_hash(4));
    ASSERT public.request_email_verification(email_a, pg_temp.fixture_hash(5)) IS NULL;
    SELECT * INTO STRICT b FROM public.register_company_for_user(a.user_id, '0995000001001', 'B');
    ASSERT (SELECT count(*) FROM public.list_session_profiles(a.user_id)) = 2;

    -- El quinto intento bloquea durante 15 minutos. Reintentar no prorroga el plazo.
    before_lock := clock_timestamp()::timestamptz(3);
    FOR n IN 1..5 LOOP
        ASSERT public.finish_login(a.user_id, cred.credential_version, false, NULL) = 'DENIED';
        ASSERT (SELECT failed_login_attempts = n AND (locked_until IS NOT NULL) = (n = 5)
                FROM public.app_user WHERE user_id = a.user_id);
    END LOOP;
    SELECT locked_until INTO blocked_until FROM public.app_user WHERE user_id = a.user_id;
    ASSERT blocked_until BETWEEN before_lock + interval '15 minutes'
        AND clock_timestamp()::timestamptz(3) + interval '15 minutes';
    ASSERT (SELECT password_hash IS NULL FROM public.get_login_credentials(email_a));
    ASSERT public.finish_login(a.user_id, cred.credential_version, true, pg_temp.fixture_hash(6)) = 'DENIED';
    ASSERT (SELECT locked_until = blocked_until AND failed_login_attempts = 5 FROM public.app_user WHERE user_id = a.user_id);
    ASSERT (SELECT count(*) FROM public.user_security_audit WHERE user_id = a.user_id AND operation_code = 'TEMPORARY_LOCK') = 1;
    UPDATE public.app_user SET locked_until = statement_timestamp() - interval '1 second' WHERE user_id = a.user_id;
    ASSERT public.finish_login(a.user_id, cred.credential_version, false, NULL) = 'DENIED';
    ASSERT (SELECT failed_login_attempts = 1 AND locked_until IS NULL FROM public.app_user WHERE user_id = a.user_id);
    ASSERT (SELECT count(*) FROM public.user_security_audit WHERE user_id = a.user_id AND operation_code = 'LOGIN_FAILED') = 7;

    ASSERT public.finish_login(a.user_id, cred.credential_version, true, pg_temp.fixture_hash(7)) = 'SELECT_PROFILE';
    ASSERT (SELECT failed_login_attempts = 0 AND last_login_at IS NULL FROM public.app_user WHERE user_id = a.user_id);
    ASSERT NOT public.change_password(pg_temp.fixture_hash(7), 'otra');
    SELECT * INTO STRICT context_row FROM public.open_session(
        pg_temp.fixture_hash(7), a.company_id, a.profile_id, pg_temp.fixture_hash(8));
    ASSERT context_row.user_id = a.user_id AND context_row.company_id = a.company_id;
    ASSERT NOT EXISTS (SELECT FROM public.open_session(
        pg_temp.fixture_hash(7), a.company_id, a.profile_id, pg_temp.fixture_hash(9)));
    ASSERT (SELECT profile_id FROM public.validate_session(pg_temp.fixture_hash(8))) = a.profile_id;
    ASSERT (SELECT expires_at = created_at + interval '8 hours' AND last_seen_at IS NOT NULL
        FROM public.user_session WHERE token_hash = pg_temp.fixture_hash(8));

    -- Cambiar de dispositivo y empresa. Fallar la selección o la inserción conserva la sesión anterior.
    ASSERT public.finish_login(a.user_id, cred.credential_version, true, pg_temp.fixture_hash(10)) = 'SELECT_PROFILE';
    ASSERT NOT EXISTS (SELECT FROM public.open_session(
        pg_temp.fixture_hash(10), b.company_id, a.profile_id, pg_temp.fixture_hash(11)));
    BEGIN
        PERFORM public.open_session(pg_temp.fixture_hash(10), b.company_id, b.profile_id, pg_temp.fixture_hash(8));
        RAISE EXCEPTION 'Se reutilizó una huella de sesión';
    EXCEPTION WHEN unique_violation THEN NULL;
    END;
    ASSERT EXISTS (SELECT FROM public.validate_session(pg_temp.fixture_hash(8)));
    ASSERT EXISTS (SELECT FROM public.open_session(
        pg_temp.fixture_hash(10), b.company_id, b.profile_id, pg_temp.fixture_hash(11)));
    ASSERT NOT EXISTS (SELECT FROM public.validate_session(pg_temp.fixture_hash(8)));
    ASSERT (SELECT company_id FROM public.validate_session(pg_temp.fixture_hash(11))) = b.company_id;
    ASSERT (SELECT count(*) FROM public.user_session WHERE user_id = a.user_id AND revoked_at IS NULL) = 1;
    ASSERT (SELECT count(*) FROM public.user_security_audit WHERE user_id = a.user_id AND operation_code = 'LOGIN_SUCCESS') = 2;
    BEGIN
        INSERT INTO public.user_session(user_id, company_id, profile_id, token_hash, expires_at)
        VALUES (a.user_id, a.company_id, a.profile_id, pg_temp.fixture_hash(12), clock_timestamp() + interval '1 hour');
        RAISE EXCEPTION 'Se abrió otra sesión en otra empresa';
    EXCEPTION WHEN unique_violation THEN NULL;
    END;
    UPDATE public.user_session SET created_at = clock_timestamp() - interval '1 hour',
        last_seen_at = clock_timestamp() - interval '31 minutes' WHERE token_hash = pg_temp.fixture_hash(11);
    ASSERT NOT EXISTS (SELECT FROM public.validate_session(pg_temp.fixture_hash(11)));

    -- El cambio voluntario pide la clave actual. El comprobante no puede abrir una sesión.
    ASSERT public.finish_login(a.user_id, cred.credential_version, true, pg_temp.fixture_hash(13)) = 'SELECT_PROFILE';
    ASSERT EXISTS (SELECT FROM public.open_session(
        pg_temp.fixture_hash(13), a.company_id, a.profile_id, pg_temp.fixture_hash(14)));
    ASSERT public.finish_login(a.user_id, cred.credential_version, true, pg_temp.fixture_hash(15), true) = 'PASSWORD_CHANGE';
    ASSERT NOT EXISTS (SELECT FROM public.open_session(
        pg_temp.fixture_hash(15), a.company_id, a.profile_id, pg_temp.fixture_hash(16)));
    ASSERT public.request_password_reset(email_a, pg_temp.fixture_hash(17)) = email_a;
    ASSERT public.change_password(pg_temp.fixture_hash(15), 'fixture-2');
    ASSERT NOT public.change_password(pg_temp.fixture_hash(15), 'fixture-3');
    ASSERT NOT public.reset_password(pg_temp.fixture_hash(17), 'fixture-3');
    ASSERT NOT EXISTS (SELECT FROM public.validate_session(pg_temp.fixture_hash(14)));
    ASSERT public.finish_login(a.user_id, cred.credential_version, true, pg_temp.fixture_hash(18)) = 'DENIED';

    -- El enlace más reciente se usa una sola vez, incluso si la cuenta tiene bloqueo temporal.
    ASSERT public.request_password_reset(email_a, pg_temp.fixture_hash(19)) = email_a;
    UPDATE public.account_token SET created_at = clock_timestamp() - interval '1 hour',
        expires_at = clock_timestamp() - interval '1 minute' WHERE token_hash = pg_temp.fixture_hash(19);
    ASSERT NOT public.reset_password(pg_temp.fixture_hash(19), 'fixture-3');
    ASSERT public.request_password_reset(email_a, pg_temp.fixture_hash(20)) = email_a;
    ASSERT public.request_password_reset(email_a, pg_temp.fixture_hash(21)) = email_a;
    ASSERT NOT public.reset_password(pg_temp.fixture_hash(20), 'fixture-3');
    ASSERT NOT public.verify_email(pg_temp.fixture_hash(21));
    UPDATE public.app_user SET locked_until = clock_timestamp() + interval '15 minutes', failed_login_attempts = 5
        WHERE user_id = a.user_id;
    ASSERT public.reset_password(pg_temp.fixture_hash(21), 'fixture-3');
    ASSERT NOT public.reset_password(pg_temp.fixture_hash(21), 'fixture-4');
    ASSERT (SELECT password_hash = 'fixture-3' AND locked_until IS NULL AND failed_login_attempts = 0
        AND password_changed_at IS NOT NULL FROM public.app_user WHERE user_id = a.user_id);
    ASSERT (SELECT count(*) FROM public.user_security_audit WHERE user_id = a.user_id AND operation_code = 'PASSWORD_RESET') = 1;

    UPDATE public.app_user SET requires_new_password = true WHERE user_id = a.user_id;
    SELECT * INTO STRICT cred FROM public.get_login_credentials(email_a);
    ASSERT public.finish_login(a.user_id, cred.credential_version, true, pg_temp.fixture_hash(22)) = 'PASSWORD_CHANGE';
    ASSERT public.change_password(pg_temp.fixture_hash(22), 'fixture-4');
    ASSERT (SELECT NOT requires_new_password FROM public.app_user WHERE user_id = a.user_id);
    SELECT * INTO STRICT cred FROM public.get_login_credentials(email_a);
    ASSERT public.finish_login(a.user_id, cred.credential_version, true, pg_temp.fixture_hash(23)) = 'SELECT_PROFILE';
    ASSERT EXISTS (SELECT FROM public.open_session(
        pg_temp.fixture_hash(23), b.company_id, b.profile_id, pg_temp.fixture_hash(24)));
    ASSERT public.logout_session(pg_temp.fixture_hash(24));
    ASSERT NOT public.logout_session(pg_temp.fixture_hash(24));
    ASSERT NOT EXISTS (SELECT FROM public.validate_session(pg_temp.fixture_hash(24)));

    -- Cambio de correo e inhabilitación administrativa invalidan enlaces pendientes.
    ASSERT public.request_password_reset(email_a, pg_temp.fixture_hash(25)) = email_a;
    UPDATE public.app_user SET email = 'replaced@example.test' WHERE user_id = a.user_id;
    ASSERT NOT public.reset_password(pg_temp.fixture_hash(25), 'fixture-5');
    ASSERT (SELECT email_verified_at IS NULL FROM public.app_user WHERE user_id = a.user_id);
    ASSERT public.request_email_verification('replaced@example.test', pg_temp.fixture_hash(26)) IS NOT NULL;
    UPDATE public.app_user SET is_blocked = true WHERE user_id = a.user_id;
    ASSERT public.request_password_reset('replaced@example.test', pg_temp.fixture_hash(27)) IS NULL;
    UPDATE public.app_user SET is_blocked = false WHERE user_id = a.user_id;
    ASSERT NOT public.verify_email(pg_temp.fixture_hash(26));
END;
$test$;
ROLLBACK;
