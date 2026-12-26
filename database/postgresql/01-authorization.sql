-- Ejecutar como propietario de las tablas. Solo el backend conoce el contexto de sesión.
CREATE SCHEMA IF NOT EXISTS nicole_private;
REVOKE ALL ON SCHEMA nicole_private FROM PUBLIC;

CREATE OR REPLACE FUNCTION public.has_effective_permission(
    p_user_id uuid, p_company_id uuid, p_profile_id uuid, p_code text
) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
    SELECT EXISTS (
        SELECT 1
        FROM public.app_user u
        JOIN public.company c ON c.company_id = u.company_id
        JOIN public.user_profile up ON (up.user_id, up.company_id) = (u.user_id, u.company_id)
        JOIN public.profile pr ON (pr.profile_id, pr.company_id) = (up.profile_id, up.company_id)
        JOIN public.profile_permission pp ON pp.profile_id = pr.profile_id
        JOIN public.permission pm ON pm.permission_id = pp.permission_id
        WHERE u.user_id = p_user_id AND c.company_id = p_company_id
          AND pr.profile_id = p_profile_id AND pm.code = p_code
          AND NOT u.is_blocked AND u.status = 'A' AND c.status = 'A'
          AND up.status = 'A' AND pr.status = 'A' AND pp.status = 'A' AND pm.status = 'A'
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
