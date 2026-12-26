-- Ejecutar como propietario de las tablas. Solo el backend conoce el contexto de sesión.
CREATE SCHEMA IF NOT EXISTS nicole_private;
REVOKE ALL ON SCHEMA nicole_private FROM PUBLIC;

-- Una cuenta puede tener varios perfiles por empresa. Cada fila es una sesión elegible.
CREATE OR REPLACE VIEW nicole_private.active_user_profiles AS
SELECT u.user_id, c.company_id, c.business_name, pr.profile_id, pr.name AS profile_name
FROM public.app_user u
JOIN public.user_company uc ON uc.user_id = u.user_id
JOIN public.company c ON c.company_id = uc.company_id
JOIN public.user_profile up ON (up.user_id, up.company_id) = (uc.user_id, uc.company_id)
JOIN public.profile pr ON (pr.profile_id, pr.company_id) = (up.profile_id, up.company_id)
WHERE u.status = 'A' AND NOT u.is_blocked AND uc.status = 'A' AND NOT uc.is_blocked
  AND c.status = 'A' AND up.status = 'A' AND pr.status = 'A';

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
