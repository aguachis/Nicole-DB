-- Las operaciones globales resuelven al actor con la huella de la sesión personal.
-- No aceptan el UUID de un administrador ni un perfil empresarial como autorización.
CREATE OR REPLACE FUNCTION nicole_private.require_platform_permission(p_session_hash bytea, p_code text)
RETURNS uuid LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
    actor uuid;
BEGIN
    SELECT s.user_id INTO actor
    FROM nicole_private.active_sessions s
    JOIN nicole_private.active_platform_permissions pm USING (user_id)
    WHERE s.token_hash = p_session_hash AND s.session_scope = 'PERSONAL'
      AND NOT s.must_update AND pm.permission_code = p_code
    FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Operación de plataforma no autorizada' USING ERRCODE = 'N3001';
    END IF;
    RETURN actor;
END;
$$;
REVOKE EXECUTE ON FUNCTION nicole_private.require_platform_permission FROM PUBLIC;

CREATE OR REPLACE FUNCTION public.list_registered_companies(p_session_hash bytea)
RETURNS TABLE (
    company_id uuid, identification varchar, business_name varchar,
    registered_at timestamptz, approval_pending boolean, approved_at timestamptz
)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
BEGIN
    PERFORM nicole_private.require_platform_permission(p_session_hash, 'platform.company.list');
    RETURN QUERY
    SELECT c.company_id, c.identification, c.business_name, c.created_at, a.company_id IS NULL, a.approved_at
    FROM public.company c LEFT JOIN public.company_approval a ON a.company_id = c.company_id
    ORDER BY a.company_id IS NULL DESC, c.created_at DESC, c.company_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.list_registered_companies FROM PUBLIC;

CREATE OR REPLACE FUNCTION public.approve_company(p_session_hash bytea, p_target_company_id uuid)
RETURNS text LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
    actor uuid := nicole_private.require_platform_permission(p_session_hash, 'platform.company.approve');
BEGIN
    IF NOT EXISTS (SELECT FROM public.company c WHERE c.company_id = p_target_company_id) THEN
        RAISE EXCEPTION 'Empresa no registrada' USING ERRCODE = 'N4003';
    END IF;
    -- Una misma cuenta puede tener ambos tipos de acceso. Exigir revisión independiente.
    IF EXISTS (SELECT FROM public.user_company uc
               WHERE uc.company_id = p_target_company_id AND uc.user_id = actor) THEN
        RAISE EXCEPTION 'Se requiere otro superadministrador' USING ERRCODE = 'N3001';
    END IF;

    -- La PK serializa aprobaciones simultáneas. La primera conserva su responsable y fecha.
    INSERT INTO public.company_approval (company_id, approved_by)
    VALUES (p_target_company_id, actor)
    ON CONFLICT (company_id) DO NOTHING;
    RETURN CASE WHEN FOUND THEN 'APPROVED' ELSE 'NOOP' END;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.approve_company FROM PUBLIC;
