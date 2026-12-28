-- Solo un comprobante obtenido tras validar la contraseña permite elegir empresa y perfil.
-- Mantener el bloqueo de la cuenta hasta confirmar la sustitución de la sesión anterior.
CREATE OR REPLACE FUNCTION public.open_session(
    p_selection_hash bytea, p_company_id uuid, p_profile_id uuid, p_session_hash bytea
) RETURNS TABLE (user_id uuid, company_id uuid, profile_id uuid, expires_at timestamptz)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
    account_id uuid;
    opened timestamptz(3);
BEGIN
    IF octet_length(p_session_hash) IS DISTINCT FROM 32 OR p_session_hash = p_selection_hash THEN
        RAISE EXCEPTION 'Se requiere una huella de sesión independiente' USING ERRCODE = 'N1001';
    END IF;
    account_id := nicole_private.lock_token_account(p_selection_hash, 'SELECT_PROFILE');
    IF account_id IS NULL THEN RETURN; END IF;
    PERFORM FROM nicole_private.active_user_profiles p
    WHERE p.user_id = account_id AND p.company_id = p_company_id AND p.profile_id = p_profile_id
    FOR SHARE;
    IF NOT FOUND THEN RETURN; END IF;
    IF NOT nicole_private.consume_account_token(p_selection_hash, 'SELECT_PROFILE') THEN RETURN; END IF;

    opened := clock_timestamp();
    UPDATE public.user_session s SET revoked_at = greatest(s.created_at, opened),
        revoked_by = account_id, revocation_code = 'SESSION_REVOKED'
    WHERE s.user_id = account_id AND s.revoked_at IS NULL;
    UPDATE public.account_token t SET revoked_at = greatest(t.created_at, opened)
    WHERE t.user_id = account_id AND t.purpose IN ('SELECT_PROFILE', 'PASSWORD_CHANGE')
      AND t.used_at IS NULL AND t.revoked_at IS NULL;

    INSERT INTO public.user_session AS s (user_id, company_id, profile_id, token_hash, created_at, expires_at)
    VALUES (account_id, p_company_id, p_profile_id, p_session_hash, opened, opened + interval '8 hours')
    RETURNING s.user_id, s.company_id, s.profile_id, s.expires_at INTO user_id, company_id, profile_id, expires_at;

    -- Dos aperturas dentro del mismo milisegundo deben dejar dos eventos de acceso.
    UPDATE public.app_user u SET last_login_at = greatest(opened, u.last_login_at + interval '1 millisecond'),
        updated_at = opened, updated_by = account_id::text WHERE u.user_id = account_id;
    RETURN NEXT;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.open_session FROM PUBLIC;

-- Comprobar de nuevo el estado tras esperar por un cierre concurrente. La actividad
-- renueva el plazo de inactividad, pero nunca amplía la vigencia absoluta.
CREATE OR REPLACE FUNCTION public.validate_session(p_session_hash bytea)
RETURNS TABLE (user_id uuid, company_id uuid, profile_id uuid, expires_at timestamptz, must_update boolean)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
    session_id uuid;
    checked_at timestamptz(3);
BEGIN
    SELECT s.user_session_id INTO session_id FROM public.user_session s
    WHERE s.token_hash = p_session_hash AND s.revoked_at IS NULL
    FOR NO KEY UPDATE;
    IF NOT FOUND THEN RETURN; END IF;
    checked_at := clock_timestamp();
    RETURN QUERY
    UPDATE public.user_session s SET last_seen_at = checked_at
    FROM nicole_private.active_sessions v JOIN public.app_user u ON u.user_id = v.user_id
    WHERE s.user_session_id = session_id AND v.user_session_id = s.user_session_id
      AND s.created_at <= checked_at AND s.expires_at > checked_at
    RETURNING s.user_id, s.company_id, s.profile_id, s.expires_at, u.must_update;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.validate_session FROM PUBLIC;

-- El cierre también funciona durante un bloqueo temporal de la cuenta.
CREATE OR REPLACE FUNCTION public.logout_session(p_session_hash bytea)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
BEGIN
    UPDATE public.user_session SET revoked_at = greatest(created_at, clock_timestamp()),
        revoked_by = user_id, revocation_code = 'LOGOUT'
    WHERE token_hash = p_session_hash AND revoked_at IS NULL;
    RETURN FOUND;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.logout_session FROM PUBLIC;
