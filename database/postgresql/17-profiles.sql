-- La creación no asigna usuarios, permisos ni delegaciones.
CREATE OR REPLACE FUNCTION public.create_profile(
    p_user_id uuid, p_company_id uuid, p_profile_id uuid,
    p_name text, p_description text DEFAULT NULL
) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
    new_id uuid;
BEGIN
    PERFORM nicole_private.require_permission(p_user_id, p_company_id, p_profile_id, 'profile.create');
    IF p_name IS NULL OR p_name !~ '[^[:space:]]' THEN
        RAISE EXCEPTION 'Se requiere el nombre del perfil' USING ERRCODE = 'N1001';
    END IF;
    INSERT INTO public.profile (company_id, name, description, created_by)
    VALUES (p_company_id, btrim(p_name), nullif(btrim(p_description), ''), p_user_id::text)
    ON CONFLICT (company_id, lower(name)) DO NOTHING RETURNING profile_id INTO new_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Ya existe un perfil con ese nombre' USING ERRCODE = 'N4001';
    END IF;
    RETURN new_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.create_profile FROM PUBLIC;

-- Bloquear en orden estable y volver a comprobar el permiso tras una espera concurrente.
CREATE OR REPLACE FUNCTION nicole_private.lock_profile_for_edit(
    p_user_id uuid, p_company_id uuid, p_profile_id uuid, p_target_profile_id uuid, p_code text
) RETURNS public.profile
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
    target public.profile;
BEGIN
    PERFORM nicole_private.require_permission(p_user_id, p_company_id, p_profile_id, p_code);
    PERFORM FROM public.profile
    WHERE company_id = p_company_id AND profile_id IN (p_profile_id, p_target_profile_id)
    ORDER BY profile_id FOR UPDATE;
    PERFORM nicole_private.require_permission(p_user_id, p_company_id, p_profile_id, p_code);
    SELECT * INTO target FROM public.profile
    WHERE company_id = p_company_id AND profile_id = p_target_profile_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Perfil no encontrado en esta empresa' USING ERRCODE = 'N2001';
    END IF;
    RETURN target;
END;
$$;
REVOKE EXECUTE ON FUNCTION nicole_private.lock_profile_for_edit FROM PUBLIC;

CREATE OR REPLACE FUNCTION public.update_profile(
    p_user_id uuid, p_company_id uuid, p_profile_id uuid, p_target_profile_id uuid, p_changes jsonb
) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
    target public.profile;
    edited public.profile;
BEGIN
    target := nicole_private.lock_profile_for_edit(
        p_user_id, p_company_id, p_profile_id, p_target_profile_id, 'profile.update');
    IF jsonb_typeof(p_changes) IS DISTINCT FROM 'object' THEN
        RAISE EXCEPTION 'Se requiere un objeto de cambios' USING ERRCODE = 'N1001';
    END IF;
    IF p_changes - ARRAY['name','description','status'] <> '{}'::jsonb
       OR EXISTS (SELECT FROM jsonb_each(p_changes) j WHERE jsonb_typeof(j.value) <> 'string'
                  AND NOT (j.key = 'description' AND j.value = 'null'::jsonb))
       OR (p_changes->>'name') !~ '[^[:space:]]' OR p_changes->>'status' NOT IN ('A','I') THEN
        RAISE EXCEPTION 'Campo o valor de perfil inválido' USING ERRCODE = 'N1001';
    END IF;
    edited := jsonb_populate_record(target, p_changes);
    IF p_changes ? 'name' THEN edited.name := btrim(edited.name); END IF;
    IF p_changes ? 'description' THEN edited.description := nullif(btrim(edited.description), ''); END IF;
    IF edited IS NOT DISTINCT FROM target THEN RETURN 'NOOP'; END IF;
    IF lower(target.name) = 'admin' AND (edited.name <> target.name OR edited.status <> target.status) THEN
        RAISE EXCEPTION 'El nombre y el estado de ADMIN están protegidos' USING ERRCODE = 'N3001';
    END IF;
    IF edited.status <> target.status AND EXISTS (
        SELECT FROM public.user_profile WHERE company_id = p_company_id AND profile_id = p_target_profile_id
        AND user_id = p_user_id AND status = 'A'
    ) THEN
        RAISE EXCEPTION 'No puede cambiar el estado de un perfil propio' USING ERRCODE = 'N3001';
    END IF;

    UPDATE public.profile SET name = edited.name, description = edited.description, status = edited.status,
        updated_by = p_user_id::text, updated_at = statement_timestamp()
    WHERE company_id = p_company_id AND profile_id = p_target_profile_id;
    RETURN 'UPDATE';
EXCEPTION WHEN unique_violation THEN
    RAISE EXCEPTION 'Ya existe un perfil con ese nombre' USING ERRCODE = 'N4001';
END;
$$;
REVOKE EXECUTE ON FUNCTION public.update_profile FROM PUBLIC;

-- La transición se audita con audit_profile_permission. Repetirla conserva la fecha y el actor.
CREATE OR REPLACE FUNCTION public.set_profile_permission(
    p_user_id uuid, p_company_id uuid, p_profile_id uuid,
    p_target_profile_id uuid, p_code text, p_enabled boolean
) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
    target public.profile;
    permission_key uuid;
    operation text;
BEGIN
    target := nicole_private.lock_profile_for_edit(
        p_user_id, p_company_id, p_profile_id, p_target_profile_id, 'permission.assign');
    IF p_enabled IS NULL OR p_code IS NULL OR p_code !~ '[^[:space:]]' THEN
        RAISE EXCEPTION 'Indique el permiso y el estado' USING ERRCODE = 'N1001';
    END IF;
    IF lower(target.name) = 'admin' OR EXISTS (
        SELECT FROM public.user_profile WHERE company_id = p_company_id AND profile_id = p_target_profile_id
        AND user_id = p_user_id AND status = 'A'
    ) THEN
        RAISE EXCEPTION 'No puede modificar los permisos de ADMIN ni de sus perfiles' USING ERRCODE = 'N3001';
    END IF;
    SELECT pm.permission_id INTO permission_key FROM public.permission pm
    WHERE pm.code = p_code AND (NOT p_enabled OR pm.status = 'A') FOR SHARE;
    IF NOT FOUND OR (p_enabled AND target.status <> 'A') THEN
        RAISE EXCEPTION 'Permiso o perfil no disponible' USING ERRCODE = 'N2002';
    END IF;
    IF p_enabled THEN
        PERFORM nicole_private.require_permission(p_user_id, p_company_id, p_profile_id, p_code);
        INSERT INTO public.profile_permission (profile_id, permission_id, created_by)
        VALUES (p_target_profile_id, permission_key, p_user_id::text)
        ON CONFLICT (profile_id, permission_id) DO UPDATE
            SET status = 'A', updated_by = p_user_id::text, updated_at = statement_timestamp()
            WHERE profile_permission.status <> 'A'
        RETURNING CASE WHEN OLD.profile_id IS NULL THEN 'ASSIGN' ELSE 'REACTIVATE' END INTO operation;
        RETURN coalesce(operation, 'NOOP');
    END IF;
    UPDATE public.profile_permission SET status = 'I', updated_by = p_user_id::text,
        updated_at = statement_timestamp()
    WHERE profile_id = p_target_profile_id AND permission_id = permission_key AND status = 'A';
    RETURN CASE WHEN FOUND THEN 'REVOKE' ELSE 'NOOP' END;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.set_profile_permission FROM PUBLIC;
