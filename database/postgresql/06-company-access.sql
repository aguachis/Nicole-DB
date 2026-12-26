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
    PERFORM FROM public.app_user WHERE user_id = p_target_user_id AND status = 'A' AND NOT is_blocked FOR SHARE;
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

    WITH revoked AS (
        UPDATE public.user_profile SET status = 'I', updated_by = p_user_id::text, updated_at = statement_timestamp()
        WHERE user_id = p_target_user_id AND company_id = p_company_id AND status = 'A'
        RETURNING user_id, company_id, profile_id
    )
    INSERT INTO public.user_profile_audit (user_id, company_id, profile_id, operation_code, actor)
    SELECT user_id, company_id, profile_id, 'REVOKE', p_user_id::text FROM revoked;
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
    RETURN CASE WHEN p_blocked THEN 'BLOCK' ELSE 'UNBLOCK' END;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.set_company_access_blocked FROM PUBLIC;
