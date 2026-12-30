-- Ejecutar como propietario en una base de pruebas después de 08-audit.sql.
BEGIN;
SET LOCAL plpgsql.check_asserts = on;

DO $test$
DECLARE
    a record;
    history text;
    command text;
BEGIN
    SELECT * INTO STRICT a FROM public.register_company(
        '0993000000001', 'Auditoría', 'audit@example.test', 'fixture-hash', 'CEDULA', '1200000093', 'Ana', 'Sol');

    ASSERT (SELECT count(*) FROM public.user_profile_audit WHERE user_id = a.user_id
        AND company_id = a.company_id AND profile_id = a.profile_id AND operation_code = 'ASSIGN'
        AND database_user = session_user AND actor = a.user_id::text) = 1;
    ASSERT (SELECT count(*) FROM public.profile_permission_audit WHERE profile_id = a.profile_id
        AND company_id = a.company_id AND operation_code = 'ASSIGN' AND actor = a.user_id::text) = 23;
    ASSERT NOT EXISTS (SELECT FROM public.user_security_audit WHERE user_id = a.user_id);

    -- Varias filas y un UPDATE sin cambio efectivo.
    UPDATE public.profile_permission SET status = 'I', updated_by = 'admin' WHERE profile_id = a.profile_id;
    UPDATE public.profile_permission SET status = 'I', updated_by = 'otro' WHERE profile_id = a.profile_id;
    UPDATE public.profile_permission SET status = 'A', updated_by = 'admin' WHERE profile_id = a.profile_id;
    ASSERT (SELECT count(*) FROM public.profile_permission_audit WHERE profile_id = a.profile_id) = 3 * 23;
    ASSERT (SELECT count(*) FROM public.profile_permission_audit WHERE profile_id = a.profile_id
        AND operation_code = 'REVOKE' AND actor = 'admin') = 23;
    ASSERT (SELECT count(*) FROM public.profile_permission_audit WHERE profile_id = a.profile_id
        AND operation_code = 'REACTIVATE' AND actor = 'admin') = 23;

    UPDATE public.user_company SET status = 'I', is_blocked = true, updated_by = 'admin' WHERE user_id = a.user_id;
    UPDATE public.user_company SET status = 'A', is_blocked = false, updated_by = 'admin' WHERE user_id = a.user_id;
    UPDATE public.user_company SET status = status, is_blocked = is_blocked WHERE user_id = a.user_id;
    ASSERT (SELECT array_agg(operation_code::text ORDER BY user_company_audit_id)
        FROM public.user_company_audit WHERE user_id = a.user_id)
        = ARRAY['ASSIGN', 'REVOKE', 'BLOCK', 'REACTIVATE', 'UNBLOCK'];

    -- Un error posterior revierte tanto el cambio como su historial.
    BEGIN
        UPDATE public.user_profile SET status = 'I', updated_by = '   ' WHERE user_id = a.user_id;
        ASSERT EXISTS (SELECT FROM public.user_profile_audit WHERE user_id = a.user_id
            AND operation_code = 'REVOKE' AND actor = session_user::text);
        RAISE EXCEPTION 'Deshacer la subtransacción' USING ERRCODE = 'N9999';
    EXCEPTION WHEN SQLSTATE 'N9999' THEN NULL;
    END;
    ASSERT (SELECT status FROM public.user_profile WHERE user_id = a.user_id) = 'A';
    ASSERT (SELECT count(*) FROM public.user_profile_audit WHERE user_id = a.user_id) = 1;

    UPDATE public.app_user SET failed_login_attempts = 1, locked_until = statement_timestamp() + interval '5 minutes',
        updated_by = 'auth' WHERE user_id = a.user_id;
    UPDATE public.app_user SET failed_login_attempts = 0, locked_until = NULL, last_login_at = clock_timestamp(),
        updated_by = 'auth' WHERE user_id = a.user_id;
    UPDATE public.app_user SET password_hash = 'updated-fixture-hash', password_changed_at = clock_timestamp(),
        email_verified_at = clock_timestamp(), updated_by = 'auth' WHERE user_id = a.user_id;
    UPDATE public.app_user SET last_login_at = last_login_at, password_hash = password_hash,
        email_verified_at = email_verified_at, failed_login_attempts = 0 WHERE user_id = a.user_id;
    ASSERT (SELECT array_agg(operation_code::text ORDER BY operation_code) FROM public.user_security_audit
        WHERE user_id = a.user_id) = ARRAY['EMAIL_VERIFIED', 'LOGIN_FAILED', 'LOGIN_SUCCESS', 'PASSWORD_CHANGED', 'TEMPORARY_LOCK'];
    ASSERT NOT EXISTS (SELECT FROM public.user_security_audit WHERE user_id = a.user_id
        AND (actor <> 'auth' OR database_user <> session_user OR company_id IS NOT NULL));

    FOREACH history IN ARRAY ARRAY['person_audit', 'profile_delegation_audit', 'company_invitation_history',
        'company_audit', 'company_hierarchy_audit', 'user_profile_audit',
        'profile_permission_audit', 'user_company_audit', 'user_security_audit'] LOOP
        FOREACH command IN ARRAY ARRAY['UPDATE public.%I SET occurred_at = occurred_at', 'DELETE FROM public.%I', 'TRUNCATE public.%I'] LOOP
            BEGIN
                EXECUTE format(command, history);
                RAISE EXCEPTION 'Se admitió % sobre %', command, history;
            EXCEPTION WHEN SQLSTATE 'N4003' THEN NULL;
            END;
        END LOOP;
    END LOOP;
END;
$test$;
ROLLBACK;
