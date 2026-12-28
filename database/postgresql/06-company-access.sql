-- El permiso del perfil abarca todas las sucursales de la empresa elegida.
CREATE OR REPLACE FUNCTION public.list_company_branches(
    p_user_id uuid, p_company_id uuid, p_profile_id uuid
) RETURNS TABLE (
    company_branch_id uuid, establishment_code varchar, branch_name varchar,
    company_emission_point_id uuid, emission_point_code varchar, emission_point_name varchar
)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
BEGIN
    PERFORM nicole_private.require_permission(p_user_id, p_company_id, p_profile_id, 'company.read');
    RETURN QUERY
    SELECT b.company_branch_id, b.establishment_code, b.branch_name,
           ep.company_emission_point_id, ep.emission_point_code, ep.name
    FROM public.company_branch b
    LEFT JOIN public.company_emission_point ep ON ep.company_branch_id = b.company_branch_id AND ep.status = 'A'
    WHERE b.company_id = p_company_id AND b.status = 'A'
    ORDER BY b.establishment_code, ep.emission_point_code;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.list_company_branches FROM PUBLIC;

-- El backend verifica la identidad y el consentimiento del titular antes de vincular su UUID.
CREATE OR REPLACE FUNCTION public.assign_company_access(
    p_user_id uuid, p_company_id uuid, p_profile_id uuid,
    p_target_user_id uuid, p_target_profile_id uuid, p_identity_confirmed boolean
) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
BEGIN
    PERFORM nicole_private.require_permission(p_user_id, p_company_id, p_profile_id, 'company.access.assign');
    PERFORM nicole_private.require_permission(p_user_id, p_company_id, p_profile_id, 'profile.assign');
    IF p_identity_confirmed IS NOT TRUE OR p_user_id = p_target_user_id THEN
        RAISE EXCEPTION 'Se requiere otra cuenta verificada' USING ERRCODE = 'N4002';
    END IF;
    PERFORM FROM nicole_private.active_accounts WHERE user_id = p_target_user_id FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Cuenta no disponible' USING ERRCODE = 'N4003';
    END IF;
    PERFORM nicole_private.check_profile_delegation(p_user_id, p_company_id, p_profile_id, p_target_profile_id);
    RETURN nicole_private.assign_company_profile(p_target_user_id, p_company_id, p_target_profile_id, p_user_id::text);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.assign_company_access FROM PUBLIC;

-- La revocación conserva el historial y desactiva todos los perfiles locales.
-- Una nueva asignación solo reactiva el perfil elegido.
CREATE OR REPLACE FUNCTION public.revoke_company_access(
    p_user_id uuid, p_company_id uuid, p_profile_id uuid, p_target_user_id uuid
) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
BEGIN
    PERFORM nicole_private.require_permission(p_user_id, p_company_id, p_profile_id, 'company.access.revoke');
    PERFORM nicole_private.require_permission(p_user_id, p_company_id, p_profile_id, 'profile.revoke');
    IF p_user_id = p_target_user_id THEN
        RAISE EXCEPTION 'No puede revocar su propio acceso' USING ERRCODE = 'N3001';
    END IF;
    UPDATE public.user_company SET status = 'I', updated_by = p_user_id::text, updated_at = statement_timestamp()
    WHERE user_id = p_target_user_id AND company_id = p_company_id AND status = 'A';
    IF NOT FOUND THEN RETURN 'NOOP'; END IF;

    -- La reactivación posterior no recupera sesiones revocadas.
    UPDATE public.user_session SET revoked_at = greatest(created_at, statement_timestamp()),
        revoked_by = p_user_id, revocation_code = 'SESSION_REVOKED'
    WHERE user_id = p_target_user_id AND company_id = p_company_id AND revoked_at IS NULL;

    UPDATE public.user_profile SET status = 'I', updated_by = p_user_id::text, updated_at = statement_timestamp()
    WHERE user_id = p_target_user_id AND company_id = p_company_id AND status = 'A';
    RETURN 'REVOKE';
END;
$$;
REVOKE EXECUTE ON FUNCTION public.revoke_company_access FROM PUBLIC;

-- El bloqueo temporal conserva las asignaciones y nunca modifica el bloqueo global.
CREATE OR REPLACE FUNCTION public.set_company_access_blocked(
    p_user_id uuid, p_company_id uuid, p_profile_id uuid, p_target_user_id uuid, p_blocked boolean
) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
BEGIN
    IF p_blocked IS NULL THEN
        RAISE EXCEPTION 'Falta indicar el bloqueo' USING ERRCODE = 'N1001';
    END IF;
    PERFORM nicole_private.require_permission(p_user_id, p_company_id, p_profile_id,
        CASE WHEN p_blocked THEN 'company.access.revoke' ELSE 'company.access.assign' END);
    IF p_user_id = p_target_user_id THEN
        RAISE EXCEPTION 'No puede modificar su propio bloqueo' USING ERRCODE = 'N3001';
    END IF;
    UPDATE public.user_company
    SET is_blocked = p_blocked, updated_by = p_user_id::text, updated_at = statement_timestamp()
    WHERE user_id = p_target_user_id AND company_id = p_company_id AND is_blocked <> p_blocked;
    IF NOT FOUND THEN RETURN 'NOOP'; END IF;
    IF p_blocked THEN
        UPDATE public.user_session SET revoked_at = greatest(created_at, statement_timestamp()),
            revoked_by = p_user_id, revocation_code = 'SESSION_REVOKED'
        WHERE user_id = p_target_user_id AND company_id = p_company_id AND revoked_at IS NULL;
    END IF;
    RETURN CASE WHEN p_blocked THEN 'BLOCK' ELSE 'UNBLOCK' END;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.set_company_access_blocked FROM PUBLIC;
