-- El llamador ha bloqueado la cuenta y comprobado el destino. Tanto la apertura
-- como la rotación sustituyen la sesión y cancelan los comprobantes pendientes.
CREATE OR REPLACE FUNCTION nicole_private.replace_session(
    p_user_id uuid, p_company_id uuid, p_profile_id uuid, p_session_hash bytea,
    p_opened timestamptz, p_expires_at timestamptz
) RETURNS void LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp
AS $$
BEGIN
    UPDATE public.user_session SET revoked_at = greatest(created_at, p_opened),
        revoked_by = p_user_id, revocation_code = 'SESSION_REVOKED'
    WHERE user_id = p_user_id AND revoked_at IS NULL;
    UPDATE public.account_token SET revoked_at = greatest(created_at, p_opened)
    WHERE user_id = p_user_id AND purpose IN ('SELECT_PROFILE', 'PASSWORD_CHANGE')
      AND used_at IS NULL AND revoked_at IS NULL;
    INSERT INTO public.user_session (user_id, session_scope, company_id, profile_id, token_hash, created_at, expires_at)
    VALUES (p_user_id, CASE WHEN p_company_id IS NULL THEN 'PERSONAL' ELSE 'COMPANY' END,
            p_company_id, p_profile_id, p_session_hash, p_opened, p_expires_at);
END;
$$;
REVOKE EXECUTE ON FUNCTION nicole_private.replace_session FROM PUBLIC;

-- La selección inicial sin pares abre PERSONAL con el mismo comprobante de un solo uso.
-- Mantener el bloqueo de la cuenta hasta confirmar la sustitución de la sesión anterior.
CREATE OR REPLACE FUNCTION public.open_session(
    p_selection_hash bytea, p_company_id uuid, p_profile_id uuid, p_session_hash bytea
) RETURNS TABLE (user_id uuid, session_scope text, company_id uuid, profile_id uuid, expires_at timestamptz)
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
    IF p_company_id IS NULL AND p_profile_id IS NULL THEN
        IF NOT EXISTS (SELECT FROM nicole_private.active_accounts a WHERE a.user_id = account_id)
           OR EXISTS (SELECT FROM nicole_private.active_user_profiles p WHERE p.user_id = account_id)
        THEN RETURN; END IF;
        session_scope := 'PERSONAL';
    ELSE
        PERFORM FROM nicole_private.active_user_profiles p
        WHERE p.user_id = account_id AND p.company_id = p_company_id AND p.profile_id = p_profile_id
        FOR SHARE;
        IF NOT FOUND THEN RETURN; END IF;
        session_scope := 'COMPANY';
    END IF;
    IF NOT nicole_private.consume_account_token(p_selection_hash, 'SELECT_PROFILE') THEN RETURN; END IF;

    opened := clock_timestamp();
    user_id := account_id;
    company_id := p_company_id;
    profile_id := p_profile_id;
    expires_at := opened + interval '8 hours';
    PERFORM nicole_private.replace_session(user_id, company_id, profile_id, p_session_hash, opened, expires_at);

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
RETURNS TABLE (user_id uuid, session_scope text, company_id uuid, profile_id uuid, expires_at timestamptz, must_update boolean)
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
    FROM nicole_private.active_sessions v
    WHERE s.user_session_id = session_id AND v.user_session_id = s.user_session_id
      AND s.created_at <= checked_at AND s.expires_at > checked_at
    RETURNING s.user_id, s.session_scope, s.company_id, s.profile_id, s.expires_at, v.must_update;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.validate_session FROM PUBLIC;

-- Una sola actualización de actividad. Los nombres personales proceden de la cuenta.
CREATE OR REPLACE FUNCTION public.get_session_context(p_session_hash bytea)
RETURNS TABLE (
    user_id uuid, session_scope text, display_name text, company_id uuid, business_name text,
    profile_id uuid, profile_name text, expires_at timestamptz, must_update boolean,
    requires_setup boolean, permissions text[], platform_permissions text[]
)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
    current_session record;
BEGIN
    SELECT * INTO current_session FROM public.validate_session(p_session_hash);
    IF NOT FOUND THEN RETURN; END IF;
    RETURN QUERY
    SELECT u.user_id, current_session.session_scope, concat_ws(' ', u.first_name, u.middle_name, u.last_name),
        c.company_id, c.business_name::text, p.profile_id, p.name::text, current_session.expires_at, u.must_update,
        CASE WHEN c.company_id IS NOT NULL THEN c.setup_completed_at IS NULL END,
        ARRAY(SELECT DISTINCT pm.code::text FROM nicole_private.active_profile_permissions pm
              WHERE pm.profile_id = p.profile_id AND NOT u.must_update ORDER BY 1),
        ARRAY(SELECT DISTINCT pp.permission_code::text FROM nicole_private.active_platform_permissions pp
              WHERE current_session.session_scope = 'PERSONAL' AND NOT u.must_update
                AND pp.user_id = u.user_id ORDER BY 1)
    FROM public.app_user u
    LEFT JOIN public.company c ON c.company_id = current_session.company_id
    LEFT JOIN public.profile p ON p.company_id = c.company_id AND p.profile_id = current_session.profile_id
    WHERE u.user_id = current_session.user_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.get_session_context FROM PUBLIC;

-- Lectura interna sin renovar actividad ni mantener un bloqueo durante la comparación.
CREATE OR REPLACE FUNCTION public.get_session_credentials(p_session_hash bytea)
RETURNS TABLE (user_id uuid, credential_version uuid, password_hash text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
    SELECT u.user_id, u.credential_version, u.password_hash::text
    FROM nicole_private.active_sessions s JOIN public.app_user u USING (user_id)
    WHERE s.token_hash = p_session_hash;
$$;
REVOKE EXECUTE ON FUNCTION public.get_session_credentials FROM PUBLIC;

-- Orden de bloqueo común con el inicio, el cambio de contraseña y la apertura.
CREATE OR REPLACE FUNCTION nicole_private.lock_session_account(p_session_hash bytea)
RETURNS uuid LANGUAGE sql SET search_path = pg_catalog, pg_temp
AS $$
    SELECT u.user_id FROM public.user_session s JOIN public.app_user u USING (user_id)
    WHERE s.token_hash = p_session_hash AND s.revoked_at IS NULL
    FOR NO KEY UPDATE OF u;
$$;
REVOKE EXECUTE ON FUNCTION nicole_private.lock_session_account FROM PUBLIC;

-- Confirmar los datos ya mostrados o sustituir el conjunto de nombres de la cuenta.
-- La sesión determina el titular. La confirmación no toca las fichas de las empresas.
CREATE OR REPLACE FUNCTION public.confirm_account_data(
    p_session_hash bytea, p_first_name text DEFAULT NULL, p_last_name text DEFAULT NULL,
    p_middle_name text DEFAULT NULL
) RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
    account_id uuid := nicole_private.lock_session_account(p_session_hash);
    edit_names boolean := num_nonnulls(p_first_name, p_last_name, p_middle_name) > 0;
BEGIN
    IF account_id IS NULL OR NOT EXISTS (
        SELECT FROM public.validate_session(p_session_hash) s WHERE s.user_id = account_id AND s.must_update
    ) THEN RETURN false; END IF;
    IF edit_names AND (coalesce(p_first_name, '') !~ '[^[:space:]]' OR coalesce(p_last_name, '') !~ '[^[:space:]]')
    THEN RAISE EXCEPTION 'Se requieren nombre y apellido' USING ERRCODE = 'N1001'; END IF;

    UPDATE public.app_user SET must_update = false,
        first_name = CASE WHEN edit_names THEN btrim(p_first_name) ELSE first_name END,
        middle_name = CASE WHEN edit_names THEN nullif(btrim(p_middle_name), '') ELSE middle_name END,
        last_name = CASE WHEN edit_names THEN btrim(p_last_name) ELSE last_name END,
        updated_at = clock_timestamp(), updated_by = account_id::text
    WHERE user_id = account_id AND must_update;
    RETURN FOUND;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.confirm_account_data FROM PUBLIC;

-- Con dos huellas se vuelve al espacio personal. Entrar al ERP requiere además
-- el par, la versión y la comparación del backend, y una huella de un solo uso.
CREATE OR REPLACE FUNCTION public.switch_session(
    p_source_hash bytea, p_session_hash bytea,
    p_company_id uuid DEFAULT NULL, p_profile_id uuid DEFAULT NULL,
    p_credential_version uuid DEFAULT NULL, p_password_valid boolean DEFAULT NULL,
    p_selection_hash bytea DEFAULT NULL
) RETURNS text LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
    account_id uuid;
    source_session record;
    to_company boolean := p_company_id IS NOT NULL;
    eligible boolean;
    opened timestamptz(3);
BEGIN
    IF octet_length(p_session_hash) IS DISTINCT FROM 32 OR p_session_hash = p_source_hash
       OR p_session_hash = p_selection_hash OR p_source_hash = p_selection_hash THEN
        RAISE EXCEPTION 'Se requieren huellas independientes' USING ERRCODE = 'N1001';
    END IF;
    IF to_company <> (p_profile_id IS NOT NULL)
       OR (NOT to_company AND num_nonnulls(p_credential_version, p_password_valid, p_selection_hash) > 0)
    THEN RETURN 'CONTEXT_UNAVAILABLE'; END IF;

    account_id := nicole_private.lock_session_account(p_source_hash);
    IF account_id IS NULL THEN RETURN 'SESSION_INVALID'; END IF;
    -- Bloquear el destino antes de la fila de sesión, igual que en la baja de un perfil.
    IF to_company THEN
        PERFORM FROM nicole_private.active_user_profiles p
        WHERE (p.user_id, p.company_id, p.profile_id) = (account_id, p_company_id, p_profile_id)
        FOR SHARE;
        eligible := FOUND;
    END IF;
    PERFORM FROM public.user_session WHERE token_hash = p_source_hash AND revoked_at IS NULL FOR NO KEY UPDATE;
    IF NOT FOUND THEN RETURN 'SESSION_INVALID'; END IF;

    -- Volver a leer la vigencia después de cualquier espera, sin renovar el origen.
    SELECT s.* INTO source_session FROM nicole_private.live_sessions s
    WHERE s.token_hash = p_source_hash AND s.user_id = account_id
      AND ((s.profile_withdrawn AND NOT to_company)
           OR EXISTS (SELECT FROM nicole_private.active_sessions a WHERE a.user_session_id = s.user_session_id));
    IF NOT FOUND THEN RETURN 'SESSION_INVALID'; END IF;
    IF source_session.must_update AND NOT source_session.profile_withdrawn THEN RETURN 'CONTEXT_UNAVAILABLE'; END IF;

    IF to_company THEN
        IF p_password_valid IS NULL OR p_credential_version IS NULL THEN RETURN 'DENIED'; END IF;
        IF public.finish_login(account_id, p_credential_version, p_password_valid, p_selection_hash) <> 'SELECT_PROFILE'
        THEN RETURN 'DENIED'; END IF;
        -- Nunca dejar una selección reutilizable, ni siquiera ante un destino retirado.
        IF NOT nicole_private.consume_account_token(p_selection_hash, 'SELECT_PROFILE') OR NOT eligible
        THEN RETURN 'CONTEXT_UNAVAILABLE'; END IF;
    ELSIF source_session.session_scope <> 'COMPANY' THEN
        RETURN 'CONTEXT_UNAVAILABLE';
    END IF;

    opened := clock_timestamp();
    IF source_session.expires_at <= opened THEN RETURN 'SESSION_INVALID'; END IF;
    PERFORM nicole_private.replace_session(account_id, p_company_id, p_profile_id, p_session_hash,
                                          opened, source_session.expires_at);
    INSERT INTO public.user_security_audit (user_id, company_id, profile_id, operation_code, actor)
    VALUES (account_id, p_company_id, p_profile_id, 'CONTEXT_CHANGED', account_id::text);
    RETURN CASE WHEN source_session.profile_withdrawn THEN 'PROFILE_WITHDRAWN'
                WHEN to_company THEN 'COMPANY' ELSE 'PERSONAL' END;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.switch_session FROM PUBLIC;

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
