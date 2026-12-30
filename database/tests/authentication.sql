-- Simula la respuesta del verificador del backend con huellas ficticias. Ejecutar como propietario.
BEGIN;
SET LOCAL plpgsql.check_asserts = on;
\ir fixtures/platform-admin.sql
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
    activity_updates bigint;
    email_a constant text := 'login@example.test';
BEGIN
    SELECT * INTO STRICT a FROM public.register_company(
        '0995000000001','Empresa A',email_a,'fixture-1','CEDULA','1200000096','Ana','Paz');
    PERFORM public.approve_company(sha256('platform-fixture'), a.company_id);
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
    PERFORM public.approve_company(sha256('platform-fixture'), b.company_id);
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
    UPDATE public.person SET legal_name = 'Nombre solo local' WHERE person_id = a.person_id;
    UPDATE public.app_user SET middle_name = 'María' WHERE user_id = a.user_id;
    ASSERT (SELECT requires_setup AND permissions = ARRAY['company.setup']
            FROM public.get_session_context(pg_temp.fixture_hash(8)));
    PERFORM public.complete_company_setup(a.user_id, a.company_id, a.profile_id,
        '{"main_address":"Centro","branch_phone":"01","province_code":"01","canton_code":"0101",
          "taxpayer_type_id":"S","tax_regime_code":"GENERAL","is_accounting_required":false,
          "is_special_taxpayer":false,"is_withholding_agent":false,"is_qualified_artisan":false}');
    UPDATE public.profile_permission SET status = 'I' WHERE profile_id = a.profile_id
        AND permission_id IN (SELECT permission_id FROM public.permission WHERE code NOT IN ('company.read','client.read','user.read'));
    UPDATE public.permission SET status = 'I' WHERE code = 'user.read';
    activity_updates := pg_stat_get_xact_tuples_updated('public.user_session'::regclass);
    SELECT * INTO STRICT context_row FROM public.get_session_context(pg_temp.fixture_hash(8));
    ASSERT pg_stat_get_xact_tuples_updated('public.user_session'::regclass) = activity_updates + 1;
    ASSERT context_row.session_scope = 'COMPANY' AND context_row.display_name = 'Ana María Paz'
        AND context_row.business_name = 'Empresa A' AND context_row.profile_name = 'ADMIN'
        AND NOT context_row.must_update AND NOT context_row.requires_setup
        AND context_row.permissions = ARRAY['client.read','company.read'];
    UPDATE public.profile_permission SET status = 'I' WHERE profile_id = a.profile_id
        AND permission_id = (SELECT permission_id FROM public.permission WHERE code = 'company.read');
    ASSERT NOT public.has_effective_permission(a.user_id, a.company_id, a.profile_id, 'company.read');
    ASSERT (SELECT permissions FROM public.get_session_context(pg_temp.fixture_hash(8))) = ARRAY['client.read'];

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
    ASSERT NOT EXISTS (SELECT FROM public.get_session_credentials(pg_temp.fixture_hash(8)));
    ASSERT NOT EXISTS (SELECT FROM public.get_session_context(pg_temp.fixture_hash(8)));
    ASSERT (SELECT company_id FROM public.validate_session(pg_temp.fixture_hash(11))) = b.company_id;
    ASSERT (SELECT count(*) FROM public.user_session WHERE user_id = a.user_id AND revoked_at IS NULL) = 1;
    ASSERT (SELECT count(*) FROM public.user_security_audit WHERE user_id = a.user_id AND operation_code = 'LOGIN_SUCCESS') = 2;
    BEGIN
        INSERT INTO public.user_session(user_id, session_scope, company_id, profile_id, token_hash, expires_at)
        VALUES (a.user_id, 'COMPANY', a.company_id, a.profile_id, pg_temp.fixture_hash(12), clock_timestamp() + interval '1 hour');
        RAISE EXCEPTION 'Se abrió otra sesión en otra empresa';
    EXCEPTION WHEN unique_violation THEN NULL;
    END;
    UPDATE public.user_session SET created_at = clock_timestamp() - interval '1 hour',
        last_seen_at = clock_timestamp() - interval '31 minutes' WHERE token_hash = pg_temp.fixture_hash(11);
    ASSERT NOT EXISTS (SELECT FROM public.validate_session(pg_temp.fixture_hash(11)));
    ASSERT NOT EXISTS (SELECT FROM public.get_session_credentials(pg_temp.fixture_hash(11)));
    ASSERT NOT EXISTS (SELECT FROM public.get_session_context(pg_temp.fixture_hash(11)));

    -- El cambio voluntario pide la clave actual. El comprobante no puede abrir una sesión.
    ASSERT public.finish_login(a.user_id, cred.credential_version, true, pg_temp.fixture_hash(13)) = 'SELECT_PROFILE';
    ASSERT EXISTS (SELECT FROM public.open_session(
        pg_temp.fixture_hash(13), a.company_id, a.profile_id, pg_temp.fixture_hash(14)));
    SELECT * INTO STRICT cred FROM public.get_session_credentials(pg_temp.fixture_hash(14));
    ASSERT cred.user_id = a.user_id AND cred.password_hash = 'fixture-1';
    ASSERT public.finish_login(cred.user_id, cred.credential_version, true, pg_temp.fixture_hash(15), true) = 'PASSWORD_CHANGE';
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

-- El comprobante acredita la contraseña incluso si no hay ninguna asignación elegible.
DO $scope$
DECLARE
    a record;
    s record;
    version_id uuid;
    other_profile uuid;
    original_expiry timestamptz;
    option_count integer;
BEGIN
    SELECT * INTO STRICT a FROM public.register_company(
        '0995000002001','Empresa sin perfil','personal@example.test','fixture','CEDULA','1200000097','Ana','Paz');
    PERFORM public.approve_company(sha256('platform-fixture'), a.company_id);
    UPDATE public.app_user SET email_verified_at = clock_timestamp() WHERE user_id = a.user_id
        RETURNING credential_version INTO version_id;
    UPDATE public.user_profile SET status = 'I' WHERE user_id = a.user_id;
    ASSERT NOT EXISTS (SELECT FROM public.list_session_profiles(a.user_id));
    ASSERT NOT EXISTS (SELECT FROM public.open_session(pg_temp.fixture_hash(30), NULL, NULL, pg_temp.fixture_hash(31)));
    ASSERT public.finish_login(a.user_id, version_id, true, pg_temp.fixture_hash(30)) = 'SELECT_PROFILE';
    ASSERT (SELECT last_login_at IS NULL FROM public.app_user WHERE user_id = a.user_id);
    ASSERT NOT EXISTS (SELECT FROM public.open_session(pg_temp.fixture_hash(30), a.company_id, NULL, pg_temp.fixture_hash(31)));
    ASSERT NOT EXISTS (SELECT FROM public.open_session(pg_temp.fixture_hash(30), a.company_id, a.profile_id, pg_temp.fixture_hash(31)));
    SELECT * INTO STRICT s FROM public.open_session(pg_temp.fixture_hash(30), NULL, NULL, pg_temp.fixture_hash(31));
    ASSERT s.user_id = a.user_id AND s.session_scope = 'PERSONAL' AND s.company_id IS NULL AND s.profile_id IS NULL;
    original_expiry := s.expires_at;
    ASSERT NOT EXISTS (SELECT FROM public.open_session(pg_temp.fixture_hash(30), NULL, NULL, pg_temp.fixture_hash(32)));
    ASSERT public.finish_login(a.user_id, version_id, true, pg_temp.fixture_hash(33)) = 'SELECT_PROFILE';
    BEGIN
        ASSERT EXISTS (SELECT FROM public.open_session(pg_temp.fixture_hash(33), NULL, NULL, pg_temp.fixture_hash(34)));
        RAISE EXCEPTION 'Revertir apertura personal' USING ERRCODE = 'N9999';
    EXCEPTION WHEN SQLSTATE 'N9999' THEN NULL;
    END;
    ASSERT NOT EXISTS (SELECT FROM public.validate_session(pg_temp.fixture_hash(34)));
    SELECT * INTO STRICT s FROM public.validate_session(pg_temp.fixture_hash(31));
    ASSERT s.expires_at = original_expiry AND s.session_scope = 'PERSONAL' AND NOT s.must_update;
    SELECT * INTO STRICT s FROM public.get_session_context(pg_temp.fixture_hash(31));
    ASSERT s.session_scope = 'PERSONAL' AND s.display_name = 'Ana Paz' AND s.permissions = '{}'::text[]
        AND s.company_id IS NULL AND s.business_name IS NULL AND s.profile_id IS NULL
        AND s.profile_name IS NULL AND s.requires_setup IS NULL AND s.expires_at = original_expiry;
    ASSERT (SELECT user_id = a.user_id AND credential_version = version_id
            FROM public.get_session_credentials(pg_temp.fixture_hash(31)));
    ASSERT (SELECT used_at IS NULL FROM public.account_token WHERE token_hash = pg_temp.fixture_hash(33));
    UPDATE public.account_token SET created_at = clock_timestamp() - interval '6 minutes',
        expires_at = clock_timestamp() - interval '1 minute' WHERE token_hash = pg_temp.fixture_hash(33);
    ASSERT NOT EXISTS (SELECT FROM public.open_session(pg_temp.fixture_hash(33), NULL, NULL, pg_temp.fixture_hash(34)));
    BEGIN
        INSERT INTO public.user_session (user_id, session_scope, company_id, profile_id, token_hash, expires_at)
        VALUES (a.user_id,'PERSONAL',a.company_id,a.profile_id,pg_temp.fixture_hash(35),original_expiry);
        RAISE EXCEPTION 'Se admitió un ámbito personal con perfil';
    EXCEPTION WHEN check_violation THEN NULL;
    END;
    BEGIN
        UPDATE public.user_session SET session_scope = 'COMPANY', company_id = a.company_id WHERE user_id = a.user_id;
        RAISE EXCEPTION 'Se admitió un par incompleto';
    EXCEPTION WHEN check_violation THEN NULL;
    END;
    BEGIN
        UPDATE public.user_session SET session_scope = 'OTHER' WHERE user_id = a.user_id;
        RAISE EXCEPTION 'Se admitió un ámbito desconocido';
    EXCEPTION WHEN check_violation THEN NULL;
    END;
    BEGIN
        UPDATE public.user_session SET session_scope = 'COMPANY', company_id = a.company_id, profile_id = a.profile_id
        WHERE user_id = a.user_id;
        RAISE EXCEPTION 'Se admitió el perfil inactivo';
    EXCEPTION WHEN foreign_key_violation THEN NULL;
    END;
    BEGIN
        INSERT INTO public.user_session (user_id, session_scope, token_hash, expires_at)
        VALUES (gen_random_uuid(),'PERSONAL',pg_temp.fixture_hash(35),original_expiry);
        RAISE EXCEPTION 'Se admitió una cuenta inexistente';
    EXCEPTION WHEN foreign_key_violation THEN NULL;
    END;

    -- La aparición de una opción no habilita al ERP en una sesión personal ya abierta.
    UPDATE public.user_profile SET status = 'A' WHERE user_id = a.user_id;
    ASSERT NOT public.has_effective_permission(a.user_id, a.company_id, a.profile_id, 'company.read');
    BEGIN
        PERFORM public.list_company_branches(a.user_id, a.company_id, a.profile_id);
        RAISE EXCEPTION 'El ámbito personal autorizó una consulta empresarial';
    EXCEPTION WHEN SQLSTATE 'N3001' THEN NULL;
    END;
    ASSERT public.finish_login(a.user_id, version_id, true, pg_temp.fixture_hash(36)) = 'SELECT_PROFILE';
    ASSERT NOT EXISTS (SELECT FROM public.open_session(pg_temp.fixture_hash(36), NULL, NULL, pg_temp.fixture_hash(37)));
    SELECT count(*) INTO option_count FROM public.list_session_profiles(a.user_id);
    IF option_count = 1 THEN
        SELECT opened.* INTO STRICT s FROM public.list_session_profiles(a.user_id) p
        CROSS JOIN LATERAL public.open_session(pg_temp.fixture_hash(36), p.company_id, p.profile_id, pg_temp.fixture_hash(37)) opened;
    END IF;
    ASSERT s.session_scope = 'COMPANY' AND s.company_id = a.company_id AND s.profile_id = a.profile_id;
    ASSERT NOT EXISTS (SELECT FROM public.validate_session(pg_temp.fixture_hash(31)));
    ASSERT EXISTS (SELECT FROM public.user_security_audit WHERE user_id = a.user_id
        AND operation_code = 'SESSION_REVOKED' AND company_id IS NULL);
    INSERT INTO public.profile (company_id, name, created_by) VALUES (a.company_id, 'Sin permisos', 'test')
    RETURNING profile_id INTO other_profile;
    INSERT INTO public.user_profile (company_id, user_id, profile_id, created_by)
    VALUES (a.company_id, a.user_id, other_profile, 'test');
    ASSERT public.finish_login(a.user_id, version_id, true, pg_temp.fixture_hash(38)) = 'SELECT_PROFILE';
    ASSERT (SELECT count(*) = 2 AND count(DISTINCT company_id) = 1 FROM public.list_session_profiles(a.user_id));
    ASSERT (SELECT profile_id FROM public.validate_session(pg_temp.fixture_hash(37))) = a.profile_id;
    ASSERT EXISTS (SELECT FROM public.open_session(pg_temp.fixture_hash(38), a.company_id, other_profile, pg_temp.fixture_hash(39)));
    ASSERT (SELECT profile_id FROM public.validate_session(pg_temp.fixture_hash(39))) = other_profile;
    SELECT * INTO STRICT s FROM public.get_session_context(pg_temp.fixture_hash(39));
    ASSERT s.profile_name = 'Sin permisos' AND s.permissions = '{}'::text[] AND s.requires_setup;
    ASSERT NOT public.has_effective_permission(a.user_id, a.company_id, a.profile_id, 'company.read');
    ASSERT NOT public.has_effective_permission(a.user_id, a.company_id, other_profile, 'company.read');
    ASSERT (SELECT count(*) FROM public.user_session WHERE user_id = a.user_id AND revoked_at IS NULL) = 1;
END;
$scope$;

DO $transitions$
DECLARE
    a record;
    b record;
    other_account record;
    cred record;
    original_expiry timestamptz;
    other_version uuid;
    untouched jsonb;
BEGIN
    SELECT * INTO STRICT a FROM public.register_company(
        '0995000003001','Origen','switch@example.test','fixture','CEDULA','1200000098','Ana','Paz');
    PERFORM public.approve_company(sha256('platform-fixture'), a.company_id);
    SELECT * INTO STRICT other_account FROM public.register_company(
        '0995000004001','Independiente','other@example.test','other','CEDULA','1200000098','Ana','Paz');
    PERFORM public.approve_company(sha256('platform-fixture'), other_account.company_id);
    UPDATE public.app_user SET email_verified_at = clock_timestamp() WHERE user_id IN (a.user_id,other_account.user_id);
    SELECT * INTO STRICT b FROM public.register_company_for_user(a.user_id, '0995000005001', 'Destino');
    PERFORM public.approve_company(sha256('platform-fixture'), b.company_id);
    SELECT * INTO STRICT cred FROM public.get_login_credentials('switch@example.test');
    SELECT credential_version INTO STRICT other_version FROM public.get_login_credentials('other@example.test');
    ASSERT public.finish_login(a.user_id, cred.credential_version, true, pg_temp.fixture_hash(40)) = 'SELECT_PROFILE';
    ASSERT public.finish_login(other_account.user_id, other_version, true, pg_temp.fixture_hash(41)) = 'SELECT_PROFILE';
    ASSERT EXISTS (SELECT FROM public.open_session(pg_temp.fixture_hash(40), a.company_id, a.profile_id, pg_temp.fixture_hash(42)));
    ASSERT EXISTS (SELECT FROM public.open_session(pg_temp.fixture_hash(41), other_account.company_id,
                   other_account.profile_id, pg_temp.fixture_hash(43)));
    -- Simular tres horas transcurridas para detectar cualquier prórroga.
    UPDATE public.user_session SET created_at = created_at - interval '3 hours',
        last_seen_at = clock_timestamp(), expires_at = expires_at - interval '3 hours'
    WHERE token_hash = pg_temp.fixture_hash(42) RETURNING expires_at INTO original_expiry;
    ASSERT public.switch_session(pg_temp.fixture_hash(42), pg_temp.fixture_hash(44)) = 'PERSONAL';
    ASSERT NOT EXISTS (SELECT FROM public.validate_session(pg_temp.fixture_hash(42)));
    ASSERT (SELECT session_scope = 'PERSONAL' AND expires_at = original_expiry AND permissions = '{}'::text[]
        FROM public.get_session_context(pg_temp.fixture_hash(44)));
    ASSERT public.switch_session(pg_temp.fixture_hash(44), pg_temp.fixture_hash(45), a.company_id, a.profile_id) = 'DENIED';
    ASSERT public.switch_session(pg_temp.fixture_hash(44), pg_temp.fixture_hash(45), a.company_id, a.profile_id,
        other_version, true, pg_temp.fixture_hash(46)) = 'DENIED';
    SELECT * INTO STRICT cred FROM public.get_session_credentials(pg_temp.fixture_hash(44));
    ASSERT cred.user_id = a.user_id AND cred.password_hash = 'fixture';
    ASSERT public.switch_session(pg_temp.fixture_hash(44), pg_temp.fixture_hash(45), a.company_id, a.profile_id,
        cred.credential_version, false) = 'DENIED';
    ASSERT (SELECT failed_login_attempts FROM public.app_user WHERE user_id = a.user_id) = 1;
    ASSERT EXISTS (SELECT FROM public.validate_session(pg_temp.fixture_hash(44)));
    ASSERT public.switch_session(pg_temp.fixture_hash(44), pg_temp.fixture_hash(45), a.company_id, a.profile_id,
        cred.credential_version, true, pg_temp.fixture_hash(46)) = 'COMPANY';
    ASSERT NOT EXISTS (SELECT FROM public.get_session_credentials(pg_temp.fixture_hash(44)));
    ASSERT NOT EXISTS (SELECT FROM public.open_session(pg_temp.fixture_hash(46), b.company_id, b.profile_id, pg_temp.fixture_hash(47)));
    UPDATE public.user_profile SET status = 'I' WHERE profile_id = b.profile_id;
    ASSERT public.switch_session(pg_temp.fixture_hash(45), pg_temp.fixture_hash(47), b.company_id, b.profile_id,
        cred.credential_version, true, pg_temp.fixture_hash(48)) = 'CONTEXT_UNAVAILABLE';
    ASSERT (SELECT profile_id = a.profile_id AND expires_at = original_expiry FROM public.validate_session(pg_temp.fixture_hash(45)));
    ASSERT NOT EXISTS (SELECT FROM public.open_session(pg_temp.fixture_hash(48), a.company_id, a.profile_id, pg_temp.fixture_hash(47)));
    UPDATE public.user_profile SET status = 'A' WHERE profile_id = b.profile_id;
    ASSERT public.switch_session(pg_temp.fixture_hash(45), pg_temp.fixture_hash(47), b.company_id, b.profile_id,
        cred.credential_version, true, pg_temp.fixture_hash(49)) = 'COMPANY';
    ASSERT NOT EXISTS (SELECT FROM public.get_session_context(pg_temp.fixture_hash(45)));
    ASSERT (SELECT business_name = 'Destino' AND expires_at = original_expiry FROM public.get_session_context(pg_temp.fixture_hash(47)));
    ASSERT (SELECT count(*) FROM public.user_security_audit WHERE user_id = a.user_id AND operation_code = 'CONTEXT_CHANGED') = 3;
    ASSERT (SELECT count(*) FROM public.user_security_audit WHERE user_id = a.user_id AND operation_code = 'LOGIN_SUCCESS') = 1;
    ASSERT EXISTS (SELECT FROM public.user_security_audit WHERE user_id = a.user_id AND operation_code = 'CONTEXT_CHANGED'
        AND company_id = b.company_id AND profile_id = b.profile_id);

    -- Retirar y volver a conceder el perfil antes de la siguiente petición no rescata su sesión.
    UPDATE public.user_profile SET status = 'I' WHERE profile_id = b.profile_id;
    ASSERT NOT EXISTS (SELECT FROM public.get_session_credentials(pg_temp.fixture_hash(47)));
    UPDATE public.user_profile SET status = 'A' WHERE profile_id = b.profile_id;
    ASSERT NOT EXISTS (SELECT FROM public.validate_session(pg_temp.fixture_hash(47)));
    ASSERT NOT public.has_effective_permission(a.user_id, b.company_id, b.profile_id, 'company.read');
    ASSERT public.switch_session(pg_temp.fixture_hash(47), pg_temp.fixture_hash(50), a.company_id, a.profile_id,
        cred.credential_version, true, pg_temp.fixture_hash(51)) = 'SESSION_INVALID';
    ASSERT public.switch_session(pg_temp.fixture_hash(47), pg_temp.fixture_hash(50)) = 'PROFILE_WITHDRAWN';
    ASSERT public.switch_session(pg_temp.fixture_hash(47), pg_temp.fixture_hash(51)) = 'SESSION_INVALID';
    ASSERT (SELECT session_scope = 'PERSONAL' AND expires_at = original_expiry FROM public.validate_session(pg_temp.fixture_hash(50)));
    ASSERT public.switch_session(pg_temp.fixture_hash(50), pg_temp.fixture_hash(51), a.company_id, a.profile_id,
        cred.credential_version, true, pg_temp.fixture_hash(52)) = 'COMPANY';
    UPDATE public.profile SET status = 'I' WHERE profile_id = a.profile_id;
    ASSERT NOT EXISTS (SELECT FROM public.get_session_context(pg_temp.fixture_hash(51)));
    ASSERT public.logout_session(pg_temp.fixture_hash(51));
    ASSERT public.switch_session(pg_temp.fixture_hash(51), pg_temp.fixture_hash(53)) = 'SESSION_INVALID';
    ASSERT public.finish_login(a.user_id, cred.credential_version, true, pg_temp.fixture_hash(54)) = 'SELECT_PROFILE';
    ASSERT EXISTS (SELECT FROM public.open_session(pg_temp.fixture_hash(54), b.company_id, b.profile_id, pg_temp.fixture_hash(55)));
    UPDATE public.user_profile SET status = 'I' WHERE user_id = a.user_id;
    ASSERT NOT EXISTS (SELECT FROM public.list_session_profiles(a.user_id));
    ASSERT (SELECT bool_and(status = 'A') FROM public.user_company WHERE user_id = a.user_id);
    UPDATE public.user_session SET created_at = clock_timestamp() - interval '31 minutes' WHERE token_hash = pg_temp.fixture_hash(55);
    ASSERT public.switch_session(pg_temp.fixture_hash(55), pg_temp.fixture_hash(56)) = 'SESSION_INVALID';
    UPDATE public.user_session SET expires_at = clock_timestamp() - interval '1 second', last_seen_at = clock_timestamp() - interval '1 minute'
    WHERE token_hash = pg_temp.fixture_hash(55);
    ASSERT public.switch_session(pg_temp.fixture_hash(55), pg_temp.fixture_hash(56)) = 'SESSION_INVALID';

    -- La recuperación por correo conserva las fichas y la otra cuenta del mismo titular.
    ASSERT public.finish_login(a.user_id, cred.credential_version, true, pg_temp.fixture_hash(57)) = 'SELECT_PROFILE';
    ASSERT EXISTS (SELECT FROM public.open_session(pg_temp.fixture_hash(57), NULL, NULL, pg_temp.fixture_hash(58)));
    SELECT jsonb_agg(p ORDER BY p.person_id) INTO untouched FROM public.person p;
    ASSERT public.request_password_reset('switch@example.test', pg_temp.fixture_hash(59)) = 'switch@example.test';
    ASSERT public.reset_password(pg_temp.fixture_hash(59), 'new-fixture');
    ASSERT NOT EXISTS (SELECT FROM public.validate_session(pg_temp.fixture_hash(58)));
    ASSERT (SELECT jsonb_agg(p ORDER BY p.person_id) FROM public.person p) = untouched;
    ASSERT (SELECT user_id = other_account.user_id AND credential_version = other_version AND password_hash = 'other'
            FROM public.get_session_credentials(pg_temp.fixture_hash(43)));
    ASSERT (SELECT profile_id FROM public.validate_session(pg_temp.fixture_hash(43))) = other_account.profile_id;
END;
$transitions$;

DO $confirmation$
DECLARE
    a record;
    staff record;
    version_id uuid;
    initial_person jsonb;
BEGIN
    SELECT * INTO STRICT a FROM public.register_company(
        '0995000006001','Confirmación','owner@example.test','fixture','CEDULA','1200000099','Ana','Paz');
    PERFORM public.approve_company(sha256('platform-fixture'), a.company_id);
    UPDATE public.app_user SET email_verified_at = clock_timestamp() WHERE user_id = a.user_id
        RETURNING credential_version INTO version_id;
    ASSERT NOT (SELECT must_update FROM public.app_user WHERE user_id = a.user_id);
    ASSERT public.finish_login(a.user_id, version_id, true, pg_temp.fixture_hash(60)) = 'SELECT_PROFILE';
    ASSERT EXISTS (SELECT FROM public.open_session(pg_temp.fixture_hash(60), a.company_id, a.profile_id, pg_temp.fixture_hash(61)));
    PERFORM public.complete_company_setup(a.user_id, a.company_id, a.profile_id,
        '{"main_address":"Centro","branch_phone":"01","province_code":"01","canton_code":"0101",
          "taxpayer_type_id":"S","tax_regime_code":"GENERAL","is_accounting_required":false,
          "is_special_taxpayer":false,"is_withholding_agent":false,"is_qualified_artisan":false}');
    ASSERT public.set_profile_delegation(a.user_id, a.company_id, a.profile_id, a.profile_id, a.profile_id, true) = 'ASSIGN';
    PERFORM public.create_company_invitation(a.user_id, a.company_id, a.profile_id, a.profile_id,
        'staff@example.test', 'CEDULA', '1200000100', 'Elena', 'Luz', pg_temp.fixture_hash(59), 'María');
    SELECT acc.user_id, inv.person_id INTO STRICT staff
    FROM public.accept_company_invitation(pg_temp.fixture_hash(59), NULL, 'fixture-staff') acc
    JOIN public.company_invitation inv ON inv.company_id = acc.company_id AND inv.token_hash = pg_temp.fixture_hash(59);
    SELECT to_jsonb(p) INTO initial_person FROM public.person p WHERE person_id = staff.person_id;
    UPDATE public.app_user SET email_verified_at = clock_timestamp() WHERE user_id = staff.user_id
        RETURNING credential_version INTO version_id;
    ASSERT public.finish_login(staff.user_id, version_id, true, pg_temp.fixture_hash(62)) = 'SELECT_PROFILE';
    ASSERT EXISTS (SELECT FROM public.open_session(pg_temp.fixture_hash(62), a.company_id, a.profile_id, pg_temp.fixture_hash(63)));
    ASSERT (SELECT must_update AND display_name = 'Elena María Luz' FROM public.get_session_context(pg_temp.fixture_hash(63)));
    ASSERT NOT public.has_effective_permission(staff.user_id, a.company_id, a.profile_id, 'company.read');
    ASSERT NOT public.confirm_account_data(pg_temp.fixture_hash(61), 'Otro', 'Nombre');
    BEGIN
        PERFORM public.confirm_account_data(pg_temp.fixture_hash(63), 'Incompleto');
        RAISE EXCEPTION 'Se admitió modificar el nombre sin apellido';
    EXCEPTION WHEN SQLSTATE 'N1001' THEN NULL;
    END;
    ASSERT public.confirm_account_data(pg_temp.fixture_hash(63));
    ASSERT (SELECT NOT must_update AND display_name = 'Elena María Luz' FROM public.get_session_context(pg_temp.fixture_hash(63)));
    ASSERT public.has_effective_permission(staff.user_id, a.company_id, a.profile_id, 'company.read');
    ASSERT public.switch_session(pg_temp.fixture_hash(63), pg_temp.fixture_hash(64)) = 'PERSONAL';
    UPDATE public.app_user SET must_update = true WHERE user_id = staff.user_id;
    ASSERT NOT public.confirm_account_data(pg_temp.fixture_hash(63));
    ASSERT public.confirm_account_data(pg_temp.fixture_hash(64), ' Elisa ', ' Sol ');
    ASSERT NOT public.confirm_account_data(pg_temp.fixture_hash(64), 'Otra', 'Prueba');
    ASSERT (SELECT first_name = 'Elisa' AND middle_name IS NULL AND last_name = 'Sol' AND NOT must_update
            AND email = 'staff@example.test' AND phone IS NULL AND password_hash = 'fixture-staff'
            AND NOT requires_new_password AND credential_version = version_id FROM public.app_user WHERE user_id = staff.user_id);
    ASSERT (SELECT to_jsonb(p) FROM public.person p WHERE person_id = staff.person_id) = initial_person;
    ASSERT public.logout_session(pg_temp.fixture_hash(64));
    ASSERT NOT public.logout_session(pg_temp.fixture_hash(64));
    ASSERT (SELECT count(*) FROM public.user_security_audit WHERE user_id = staff.user_id
            AND operation_code = 'LOGOUT' AND company_id IS NULL AND profile_id IS NULL) = 1;
END;
$confirmation$;
ROLLBACK;
