-- La respuesta de esta función queda dentro del servicio de autenticación.
-- Si la cuenta está bloqueada, el verificador usa una huella ficticia de coste equivalente.
CREATE OR REPLACE FUNCTION public.get_login_credentials(p_email text)
RETURNS TABLE (user_id uuid, credential_version uuid, password_hash text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
    SELECT u.user_id, u.credential_version,
        CASE WHEN u.status = 'A' AND NOT u.is_blocked
              AND (u.locked_until IS NULL OR u.locked_until <= statement_timestamp())
             THEN u.password_hash::text END
    FROM public.app_user u WHERE u.email = lower(btrim(p_email));
$$;
REVOKE EXECUTE ON FUNCTION public.get_login_credentials FROM PUBLIC;

-- p_password_valid procede del verificador de confianza del backend. Nunca del navegador.
-- Los fallos se devuelven como resultado para que el contador y su auditoría se confirmen.
CREATE OR REPLACE FUNCTION public.finish_login(
    p_user_id uuid, p_credential_version uuid, p_password_valid boolean,
    p_token_hash bytea, p_for_password_change boolean DEFAULT false
) RETURNS text LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
    account public.app_user%ROWTYPE;
    checked_at timestamptz(3);
    purpose text;
BEGIN
    SELECT * INTO account FROM public.app_user WHERE user_id = p_user_id FOR NO KEY UPDATE;
    IF NOT FOUND THEN
        PERFORM public.record_unknown_login_failure();
        RETURN 'DENIED';
    END IF;
    checked_at := clock_timestamp();
    IF account.status <> 'A' OR account.is_blocked OR account.locked_until > checked_at
       OR account.credential_version IS DISTINCT FROM p_credential_version THEN
        INSERT INTO public.user_security_audit (user_id, operation_code, actor)
        VALUES (account.user_id, 'LOGIN_FAILED', session_user::text);
        RETURN 'DENIED';
    END IF;

    IF p_password_valid IS NOT TRUE THEN
        -- Al vencer el bloqueo, empezar otra serie. Separar el reinicio permite auditar
        -- el siguiente incremento incluso cuando el contador anterior estaba en cinco.
        IF account.locked_until IS NOT NULL THEN
            UPDATE public.app_user SET failed_login_attempts = 0, locked_until = NULL,
                updated_at = checked_at, updated_by = session_user::text WHERE user_id = account.user_id;
        END IF;
        UPDATE public.app_user SET failed_login_attempts = failed_login_attempts + 1,
            locked_until = CASE WHEN failed_login_attempts >= 4 THEN checked_at + interval '15 minutes' END,
            updated_at = checked_at, updated_by = session_user::text
        WHERE user_id = account.user_id;
        RETURN 'DENIED';
    END IF;

    UPDATE public.app_user SET failed_login_attempts = 0, locked_until = NULL,
        updated_at = checked_at, updated_by = account.user_id::text
    WHERE user_id = account.user_id AND (failed_login_attempts <> 0 OR locked_until IS NOT NULL);

    IF account.email_verified_at IS NULL THEN RETURN 'VERIFY_EMAIL'; END IF;
    IF account.requires_new_password OR p_for_password_change THEN
        purpose := 'PASSWORD_CHANGE';
    ELSE
        IF NOT EXISTS (SELECT FROM nicole_private.active_user_profiles WHERE user_id = account.user_id) THEN
            RETURN 'NO_ACCESS';
        END IF;
        purpose := 'SELECT_PROFILE';
    END IF;
    PERFORM nicole_private.issue_account_token(account.user_id, purpose, p_token_hash);
    RETURN purpose;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.finish_login FROM PUBLIC;
