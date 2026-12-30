-- Cada historial se vincula a la cuenta, el acceso o la asignación que le corresponde.
BEGIN;
SET LOCAL plpgsql.check_asserts = on;
\ir fixtures/platform-admin.sql

DO $test$
DECLARE
    a record;
    b record;
    read_id uuid;
    session_a uuid;
    reset_id uuid;
    hash_a bytea := decode(repeat('01', 32), 'hex');
    hash_b bytea := decode(repeat('02', 32), 'hex');
    hash_c bytea := decode(repeat('03', 32), 'hex');
BEGIN
    SELECT * INTO STRICT a FROM public.register_company(
        '0992000000001', 'Empresa A', 'one@example.test', 'fixture-hash', 'CEDULA', '1200000091', 'Leo', 'Luz');
    PERFORM public.approve_company(sha256('platform-fixture'), a.company_id);
    SELECT * INTO STRICT b FROM public.register_company(
        '0992000001001', 'Empresa B', 'two@example.test', 'fixture-hash', 'CEDULA', '1200000092', 'Eva', 'Paz');
    PERFORM public.approve_company(sha256('platform-fixture'), b.company_id);
    SELECT permission_id INTO STRICT read_id FROM public.permission WHERE code = 'user.read';

    PERFORM public.record_unknown_login_failure();
    ASSERT EXISTS (SELECT FROM public.user_security_audit WHERE user_id IS NULL
        AND operation_code = 'LOGIN_FAILED' AND actor = session_user AND database_user = session_user);
    BEGIN
        INSERT INTO public.user_security_audit (operation_code, actor) VALUES ('LOGIN_SUCCESS', 'auth');
        RAISE EXCEPTION 'Inicio de sesión sin cuenta';
    EXCEPTION WHEN check_violation THEN NULL;
    END;
    BEGIN
        INSERT INTO public.user_company_audit (user_id, company_id, operation_code, actor)
        VALUES (a.user_id, b.company_id, 'ASSIGN', 'test');
        RAISE EXCEPTION 'Se registró una vinculación inexistente';
    EXCEPTION WHEN foreign_key_violation THEN NULL;
    END;
    BEGIN
        INSERT INTO public.profile_permission_audit (company_id, profile_id, permission_id, operation_code, actor)
        VALUES (b.company_id, a.profile_id, read_id, 'ASSIGN', 'test');
        RAISE EXCEPTION 'Se aceptó un evento en otra empresa';
    EXCEPTION WHEN foreign_key_violation THEN NULL;
    END;
    BEGIN
        INSERT INTO public.profile_permission_audit (company_id, profile_id, permission_id, operation_code, actor)
        SELECT a.company_id, a.profile_id, permission_id, 'ASSIGN', 'test'
        FROM public.permission WHERE code = 'company.hierarchy.manage';
        RAISE EXCEPTION 'Se aceptó un permiso sin asignación';
    EXCEPTION WHEN foreign_key_violation THEN NULL;
    END;

    ASSERT (SELECT count(*) FROM public.user_company_audit WHERE user_id = a.user_id
        AND company_id = a.company_id AND operation_code = 'ASSIGN' AND actor = a.user_id::text) = 1;
    ASSERT (SELECT count(*) FROM public.profile_permission_audit WHERE company_id = a.company_id
        AND profile_id = a.profile_id AND permission_id = read_id AND operation_code = 'ASSIGN') = 1;

    -- La sesión conserva el perfil elegido y no puede combinar dos empresas.
    UPDATE public.app_user SET email_verified_at = clock_timestamp() WHERE user_id IN (a.user_id,b.user_id);
    INSERT INTO public.user_session (user_id, session_scope, company_id, profile_id, token_hash, expires_at)
    VALUES (a.user_id, 'COMPANY', a.company_id, a.profile_id, hash_a, statement_timestamp() + interval '1 hour')
    RETURNING user_session_id INTO session_a;
    ASSERT EXISTS (SELECT FROM nicole_private.active_sessions WHERE user_session_id = session_a);
    BEGIN
        UPDATE public.user_session SET revoked_at = statement_timestamp(), revoked_by = b.user_id,
            revocation_code = 'LOGOUT' WHERE user_session_id = session_a;
        RAISE EXCEPTION 'Se atribuyó un cierre voluntario a otra cuenta';
    EXCEPTION WHEN check_violation THEN NULL;
    END;
    BEGIN
        INSERT INTO public.user_session (user_id, session_scope, company_id, profile_id, token_hash, expires_at)
        VALUES (b.user_id, 'COMPANY', b.company_id, a.profile_id, hash_b, statement_timestamp() + interval '1 hour');
        RAISE EXCEPTION 'Se mezclaron empresas en la sesión';
    EXCEPTION WHEN foreign_key_violation THEN NULL;
    END;
    BEGIN
        INSERT INTO public.user_session (user_id, session_scope, company_id, profile_id, token_hash, expires_at)
        VALUES (b.user_id, 'COMPANY', a.company_id, a.profile_id, hash_b, statement_timestamp() + interval '1 hour');
        RAISE EXCEPTION 'Se aceptó un perfil ajeno';
    EXCEPTION WHEN foreign_key_violation THEN NULL;
    END;
    BEGIN
        INSERT INTO public.user_session (user_id, session_scope, company_id, profile_id, token_hash, expires_at)
        VALUES (b.user_id, 'COMPANY', b.company_id, b.profile_id, hash_a, statement_timestamp() + interval '1 hour');
        RAISE EXCEPTION 'Se duplicó la credencial de sesión';
    EXCEPTION WHEN unique_violation THEN NULL;
    END;
    INSERT INTO public.user_session (user_id, session_scope, company_id, profile_id, token_hash, created_at, expires_at)
    VALUES (b.user_id, 'COMPANY', b.company_id, b.profile_id, hash_b, statement_timestamp() - interval '2 hours',
        statement_timestamp() - interval '1 hour');
    ASSERT NOT EXISTS (SELECT FROM nicole_private.active_sessions WHERE token_hash = hash_b);
    UPDATE public.app_user SET is_blocked = true WHERE user_id = a.user_id;
    ASSERT NOT EXISTS (SELECT FROM nicole_private.active_sessions WHERE user_session_id = session_a);
    UPDATE public.app_user SET is_blocked = false WHERE user_id = a.user_id;
    ASSERT NOT EXISTS (SELECT FROM nicole_private.active_sessions WHERE user_session_id = session_a);
    INSERT INTO public.user_session (user_id, session_scope, company_id, profile_id, token_hash, expires_at)
    VALUES (a.user_id, 'COMPANY', a.company_id, a.profile_id, decode(repeat('04', 32), 'hex'), statement_timestamp() + interval '1 hour')
    RETURNING user_session_id INTO session_a;
    UPDATE public.user_session SET revoked_at = statement_timestamp(), revoked_by = a.user_id,
        revocation_code = 'LOGOUT' WHERE user_session_id = session_a;
    UPDATE public.user_session SET revoked_at = revoked_at WHERE user_session_id = session_a;
    ASSERT (SELECT count(*) FROM public.user_security_audit WHERE user_id = a.user_id
        AND company_id = a.company_id AND operation_code = 'LOGOUT' AND actor = a.user_id::text) = 1;
    ASSERT NOT EXISTS (SELECT FROM nicole_private.active_sessions WHERE user_session_id = session_a);

    BEGIN
        INSERT INTO public.account_token (user_id, purpose, token_hash, expires_at)
        VALUES (a.user_id, 'PASSWORD_RESET', hash_c, statement_timestamp() - interval '1 minute');
        RAISE EXCEPTION 'Se aceptó una caducidad anterior al alta';
    EXCEPTION WHEN check_violation THEN NULL;
    END;
    BEGIN
        INSERT INTO public.account_token (user_id, purpose, token_hash, expires_at)
        VALUES (a.user_id, 'PASSWORD_RESET', decode('01','hex'), statement_timestamp() + interval '1 minute');
        RAISE EXCEPTION 'Se aceptó una huella incompleta';
    EXCEPTION WHEN check_violation THEN NULL;
    END;
    INSERT INTO public.account_token (user_id, purpose, token_hash, expires_at)
    VALUES (a.user_id, 'PASSWORD_RESET', hash_c, statement_timestamp() + interval '10 minutes')
    RETURNING account_token_id INTO reset_id;
    BEGIN
        UPDATE public.account_token SET used_at = expires_at WHERE account_token_id = reset_id;
        RAISE EXCEPTION 'Se aceptó un uso fuera de plazo';
    EXCEPTION WHEN check_violation THEN NULL;
    END;
    UPDATE public.account_token SET used_at = statement_timestamp() WHERE account_token_id = reset_id;
    UPDATE public.account_token SET used_at = used_at WHERE account_token_id = reset_id;
    ASSERT (SELECT array_agg(operation_code::text ORDER BY user_security_audit_id)
            FROM public.user_security_audit WHERE user_id = a.user_id)
        = ARRAY['EMAIL_VERIFIED', 'BLOCK', 'SESSION_REVOKED', 'UNBLOCK', 'LOGOUT', 'PASSWORD_RESET_REQUESTED', 'PASSWORD_RESET'];
    BEGIN
        UPDATE public.account_token SET revoked_at = statement_timestamp() WHERE account_token_id = reset_id;
        RAISE EXCEPTION 'Se aceptó un token consumido y revocado a la vez';
    EXCEPTION WHEN check_violation THEN NULL;
    END;
END;
$test$;
ROLLBACK;
