-- La contraseña ya debe llegar como hash calculado por el backend.
CREATE OR REPLACE FUNCTION nicole_private.insert_account(
    p_person_id uuid,
    p_email text, p_password_hash text, p_actor text
) RETURNS uuid
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
    login text := lower(btrim(p_email));
    new_user uuid;
BEGIN
    IF login IS NULL OR login !~ '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$'
       OR p_password_hash IS NULL OR p_password_hash !~ '[^[:space:]]' THEN
        RAISE EXCEPTION 'Correo o hash de contraseña inválido' USING ERRCODE = 'N1001';
    END IF;
    INSERT INTO public.app_user (person_id, email, password_hash, created_by)
    VALUES (p_person_id, login, p_password_hash, p_actor)
    RETURNING user_id INTO new_user;
    RETURN new_user;
END;
$$;
REVOKE EXECUTE ON FUNCTION nicole_private.insert_account FROM PUBLIC;

-- La fila de user_company serializa asignaciones y revocaciones en esta empresa.
CREATE OR REPLACE FUNCTION nicole_private.assign_company_profile(
    p_user_id uuid, p_company_id uuid, p_profile_id uuid, p_actor text
) RETURNS text
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
    membership public.user_company%ROWTYPE;
    operation text;
BEGIN
    PERFORM FROM public.profile
    WHERE profile_id = p_profile_id AND company_id = p_company_id AND status = 'A' FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Perfil no disponible para esta empresa' USING ERRCODE = 'N4003';
    END IF;
    INSERT INTO public.user_company (user_id, company_id, created_by)
    VALUES (p_user_id, p_company_id, p_actor)
    ON CONFLICT (user_id, company_id) DO NOTHING;
    SELECT * INTO STRICT membership FROM public.user_company
    WHERE user_id = p_user_id AND company_id = p_company_id FOR UPDATE;
    IF membership.is_blocked THEN
        RAISE EXCEPTION 'Acceso bloqueado en esta empresa' USING ERRCODE = 'N3001';
    END IF;
    IF membership.status <> 'A' THEN
        UPDATE public.user_company SET status = 'A', updated_by = p_actor, updated_at = statement_timestamp()
        WHERE user_company_id = membership.user_company_id;
    END IF;

    INSERT INTO public.user_profile (user_id, company_id, profile_id, created_by)
    VALUES (p_user_id, p_company_id, p_profile_id, p_actor)
    ON CONFLICT (user_id, profile_id) DO UPDATE
        SET status = 'A', updated_by = p_actor, updated_at = statement_timestamp()
        WHERE user_profile.status <> 'A'
    RETURNING CASE WHEN OLD.user_id IS NULL THEN 'ASSIGN' ELSE 'REACTIVATE' END INTO operation;
    IF NOT FOUND THEN RETURN 'NOOP'; END IF;
    RETURN operation;
END;
$$;
REVOKE EXECUTE ON FUNCTION nicole_private.assign_company_profile FROM PUBLIC;

-- El alta inicial también crea la empresa mientras el correo está pendiente de verificación.
CREATE OR REPLACE FUNCTION nicole_private.insert_company(
    p_user_id uuid, p_company_identification text, p_business_name text,
    p_establishment_code text DEFAULT '001', p_emission_point_code text DEFAULT '001'
) RETURNS TABLE (
    company_id uuid, company_branch_id uuid, company_emission_point_id uuid,
    person_id uuid, user_id uuid, profile_id uuid
)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
    login text;
    actor text := p_user_id::text;
    company_doc text := translate(p_company_identification, ' -.', '');
    -- Lista explícita para que nuevos permisos del catálogo no se concedan por accidente.
    admin_codes constant text[] := ARRAY[
        'company.read', 'company.update',
        'user.read', 'user.create', 'user.update', 'user.deactivate',
        'profile.read', 'profile.create', 'profile.update', 'profile.assign', 'profile.revoke',
        'permission.read', 'permission.assign',
        'client.read', 'client.create', 'client.update', 'client.deactivate', 'client.reactivate'
    ];
BEGIN
    IF company_doc IS NULL OR company_doc !~ '^[0-9]{13}$'
       OR p_business_name IS NULL OR p_business_name !~ '[^[:space:]]' THEN
        RAISE EXCEPTION 'La empresa requiere un RUC de 13 dígitos y razón social' USING ERRCODE = 'N1001';
    END IF;
    IF (SELECT count(*) FROM public.permission pm WHERE pm.code = ANY(admin_codes))
        <> cardinality(admin_codes) THEN
        RAISE EXCEPTION 'Catálogo inicial de permisos incompleto' USING ERRCODE = 'N4003';
    END IF;

    SELECT u.user_id, u.person_id, u.email INTO user_id, person_id, login
    FROM public.app_user u JOIN public.person p ON p.person_id = u.person_id
    WHERE u.user_id = p_user_id AND p.status = 'A' AND p.person_type = 'N' FOR SHARE OF u, p;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Cuenta no disponible para el registro' USING ERRCODE = 'N3001';
    END IF;

    INSERT INTO public.company AS c (
        identification, business_name, email, representative_id, created_by
    ) VALUES (company_doc, btrim(p_business_name), login, person_id, actor)
    RETURNING c.company_id INTO company_id;

    INSERT INTO public.company_branch AS b (company_id, establishment_code, branch_name, email, created_by)
    VALUES (company_id, coalesce(nullif(btrim(p_establishment_code), ''), '001'), 'Matriz', login, actor)
    RETURNING b.company_branch_id INTO company_branch_id;

    INSERT INTO public.company_emission_point AS ep (company_branch_id, emission_point_code, name, created_by)
    VALUES (company_branch_id, coalesce(nullif(btrim(p_emission_point_code), ''), '001'),
            'Punto de emisión principal', actor)
    RETURNING ep.company_emission_point_id INTO company_emission_point_id;

    INSERT INTO public.profile AS pr (company_id, name, description, created_by)
    VALUES (company_id, 'ADMIN', 'Perfil administrador inicial de la empresa', actor)
    RETURNING pr.profile_id INTO profile_id;

    INSERT INTO public.profile_permission (profile_id, permission_id, created_by)
    SELECT profile_id, pm.permission_id, actor
    FROM public.permission pm WHERE pm.code = ANY(admin_codes) AND pm.status = 'A';

    PERFORM nicole_private.assign_company_profile(user_id, company_id, profile_id, actor);
    RETURN NEXT;
END;
$$;
REVOKE EXECUTE ON FUNCTION nicole_private.insert_company FROM PUBLIC;

-- Las empresas posteriores requieren una cuenta habilitada con correo verificado.
CREATE OR REPLACE FUNCTION public.register_company_for_user(
    p_user_id uuid, p_company_identification text, p_business_name text,
    p_establishment_code text DEFAULT '001', p_emission_point_code text DEFAULT '001'
) RETURNS TABLE (
    company_id uuid, company_branch_id uuid, company_emission_point_id uuid,
    person_id uuid, user_id uuid, profile_id uuid
)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
BEGIN
    PERFORM FROM nicole_private.active_accounts u WHERE u.user_id = p_user_id FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Cuenta no disponible para el registro' USING ERRCODE = 'N3001';
    END IF;
    RETURN QUERY SELECT * FROM nicole_private.insert_company(
        p_user_id, p_company_identification, p_business_name, p_establishment_code, p_emission_point_code);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.register_company_for_user FROM PUBLIC;

CREATE OR REPLACE FUNCTION public.register_company(
    p_company_identification text, p_business_name text, p_email text, p_password_hash text,
    p_type_code text, p_identification text, p_first_name text, p_last_name text,
    p_middle_name text DEFAULT NULL, p_person_phone text DEFAULT NULL,
    p_establishment_code text DEFAULT '001', p_emission_point_code text DEFAULT '001'
) RETURNS TABLE (
    company_id uuid, company_branch_id uuid, company_emission_point_id uuid,
    person_id uuid, user_id uuid, profile_id uuid
)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
    actor text := left(lower(btrim(p_email)), 80);
    new_user uuid;
BEGIN
    SELECT r.person_id INTO person_id FROM nicole_private.resolve_or_create_person(
        p_type_code, p_identification, 'N', actor, NULL, p_first_name, p_middle_name,
        p_last_name, p_person_phone => p_person_phone, p_for_user => true
    ) r;
    new_user := nicole_private.insert_account(person_id, p_email, p_password_hash, actor);
    RETURN QUERY SELECT * FROM nicole_private.insert_company(
        new_user, p_company_identification, p_business_name, p_establishment_code, p_emission_point_code
    );
END;
$$;
REVOKE EXECUTE ON FUNCTION public.register_company FROM PUBLIC;

-- Crear una cuenta auxiliar tampoco permite delegar permisos corporativos que el actor no tiene.
CREATE OR REPLACE FUNCTION nicole_private.check_profile_delegation(
    p_user_id uuid, p_company_id uuid, p_profile_id uuid, p_target_profile_id uuid
) RETURNS void
LANGUAGE plpgsql STABLE SET search_path = pg_catalog, pg_temp
AS $$
BEGIN
    IF EXISTS (
        SELECT FROM public.profile pr
        JOIN public.profile_permission pp ON pp.profile_id = pr.profile_id
        JOIN public.permission pm ON pm.permission_id = pp.permission_id
        WHERE pr.company_id = p_company_id AND pr.profile_id = p_target_profile_id AND pp.status = 'A'
          AND (pm.code LIKE 'company.hierarchy.%' OR pm.code LIKE 'company.access.%')
          AND NOT public.has_effective_permission(p_user_id, p_company_id, p_profile_id, pm.code)
    ) THEN
        RAISE EXCEPTION 'El perfil otorga permisos corporativos que no puede delegar' USING ERRCODE = 'N3001';
    END IF;
END;
$$;
REVOKE EXECUTE ON FUNCTION nicole_private.check_profile_delegation FROM PUBLIC;

CREATE OR REPLACE FUNCTION public.create_user(
    p_user_id uuid, p_company_id uuid, p_profile_id uuid, p_target_profile_id uuid,
    p_email text, p_password_hash text, p_type_code text, p_identification text,
    p_first_name text DEFAULT NULL, p_last_name text DEFAULT NULL,
    p_middle_name text DEFAULT NULL, p_person_phone text DEFAULT NULL
) RETURNS TABLE (user_id uuid, person_id uuid)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
BEGIN
    PERFORM nicole_private.require_permission(p_user_id, p_company_id, p_profile_id, 'user.create');
    PERFORM nicole_private.require_permission(p_user_id, p_company_id, p_profile_id, 'profile.assign');
    PERFORM nicole_private.check_profile_delegation(p_user_id, p_company_id, p_profile_id, p_target_profile_id);
    SELECT r.person_id INTO person_id FROM nicole_private.resolve_or_create_person(
        p_type_code, p_identification, 'N', p_user_id::text, p_user_id,
        p_first_name, p_middle_name, p_last_name, p_person_phone => p_person_phone, p_for_user => true
    ) r;
    user_id := nicole_private.insert_account(person_id, p_email, p_password_hash, p_user_id::text);
    PERFORM nicole_private.assign_company_profile(user_id, p_company_id, p_target_profile_id, p_user_id::text);
    RETURN NEXT;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.create_user FROM PUBLIC;
