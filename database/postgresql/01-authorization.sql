-- Ejecutar como propietario de las tablas. Solo el backend conoce el contexto de sesión.
CREATE SCHEMA IF NOT EXISTS nicole_private;
REVOKE ALL ON SCHEMA nicole_private FROM PUBLIC;

-- El bloqueo temporal vence por sí solo. El bloqueo administrativo exige una acción explícita.
CREATE OR REPLACE VIEW nicole_private.active_accounts AS
SELECT user_id, person_id, email
FROM public.app_user
WHERE status = 'A' AND NOT is_blocked
  AND email_verified_at IS NOT NULL AND NOT requires_new_password
  AND (locked_until IS NULL OR locked_until <= statement_timestamp());

-- Una cuenta puede tener varios perfiles por empresa. Cada fila es una sesión elegible.
CREATE OR REPLACE VIEW nicole_private.active_user_profiles AS
SELECT u.user_id, c.company_id, c.business_name, pr.profile_id, pr.name AS profile_name
FROM nicole_private.active_accounts u
JOIN public.user_company uc ON uc.user_id = u.user_id
JOIN public.company c ON c.company_id = uc.company_id
JOIN public.user_profile up ON (up.user_id, up.company_id) = (uc.user_id, uc.company_id)
JOIN public.profile pr ON (pr.profile_id, pr.company_id) = (up.profile_id, up.company_id)
WHERE uc.status = 'A' AND NOT uc.is_blocked
  AND c.status = 'A' AND up.status = 'A' AND pr.status = 'A';

-- La fila de sesión conserva el contexto elegido. Los estados se vuelven a comprobar al usarla.
CREATE OR REPLACE VIEW nicole_private.active_sessions AS
SELECT s.user_session_id, s.user_id, s.company_id, s.profile_id, s.token_hash, s.expires_at
FROM public.user_session s
JOIN nicole_private.active_user_profiles p USING (user_id, company_id, profile_id)
WHERE s.revoked_at IS NULL
  AND s.created_at <= clock_timestamp()::timestamptz(3)
  AND s.expires_at > clock_timestamp()
  AND coalesce(s.last_seen_at, s.created_at) + interval '30 minutes' > clock_timestamp();

-- El servicio de autenticación obtiene p_user_id de la cuenta autenticada.
CREATE OR REPLACE FUNCTION public.list_session_profiles(p_user_id uuid)
RETURNS TABLE (company_id uuid, business_name varchar, profile_id uuid, profile_name varchar)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
    SELECT s.company_id, s.business_name, s.profile_id, s.profile_name
    FROM nicole_private.active_user_profiles s WHERE s.user_id = p_user_id
    ORDER BY s.business_name, s.company_id, s.profile_name;
$$;
REVOKE EXECUTE ON FUNCTION public.list_session_profiles FROM PUBLIC;

CREATE OR REPLACE FUNCTION public.has_effective_permission(
    p_user_id uuid, p_company_id uuid, p_profile_id uuid, p_code text
) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
    SELECT EXISTS (
        SELECT 1
        FROM nicole_private.active_user_profiles s
        JOIN public.profile_permission pp ON pp.profile_id = s.profile_id
        JOIN public.permission pm ON pm.permission_id = pp.permission_id
        WHERE s.user_id = p_user_id AND s.company_id = p_company_id AND s.profile_id = p_profile_id
          AND pm.code = p_code AND pp.status = 'A' AND pm.status = 'A'
    );
$$;
REVOKE EXECUTE ON FUNCTION public.has_effective_permission FROM PUBLIC;

CREATE OR REPLACE FUNCTION nicole_private.require_permission(
    p_user_id uuid, p_company_id uuid, p_profile_id uuid, p_code text
) RETURNS void
LANGUAGE plpgsql STABLE SET search_path = pg_catalog, pg_temp
AS $$
BEGIN
    IF NOT public.has_effective_permission(p_user_id, p_company_id, p_profile_id, p_code) THEN
        RAISE EXCEPTION 'La sesión no está autorizada para %', p_code USING ERRCODE = 'N3001';
    END IF;
END;
$$;
REVOKE EXECUTE ON FUNCTION nicole_private.require_permission FROM PUBLIC;
