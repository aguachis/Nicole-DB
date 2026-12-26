-- La contraseña ya debe llegar como hash calculado por el backend.
CREATE OR REPLACE FUNCTION nicole_private.insert_user(
    p_person_id uuid, p_company_id uuid, p_profile_id uuid,
    p_email text, p_password_hash text, p_username text, p_actor text
) RETURNS uuid
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
    login text := lower(btrim(p_email));
    new_user uuid;
BEGIN
    IF login IS NULL OR login !~ '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$'
       OR nullif(btrim(p_password_hash), '') IS NULL THEN
        RAISE EXCEPTION 'Correo o hash de contraseña inválido' USING ERRCODE = 'N1001';
    END IF;
    PERFORM FROM public.profile
    WHERE profile_id = p_profile_id AND company_id = p_company_id AND status = 'A' FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Perfil no disponible para esta empresa' USING ERRCODE = 'N4003';
    END IF;
    INSERT INTO public.app_user (person_id, company_id, email, password_hash, username, created_by)
    VALUES (p_person_id, p_company_id, login, p_password_hash, nullif(btrim(p_username), ''), p_actor)
    RETURNING user_id INTO new_user;

    INSERT INTO public.user_profile (user_id, company_id, profile_id, created_by)
    VALUES (new_user, p_company_id, p_profile_id, p_actor);
    INSERT INTO public.user_profile_audit (user_id, company_id, profile_id, operation_code, actor)
    VALUES (new_user, p_company_id, p_profile_id, 'ASSIGN', p_actor);
    RETURN new_user;
END;
$$;
REVOKE EXECUTE ON FUNCTION nicole_private.insert_user FROM PUBLIC;

CREATE OR REPLACE FUNCTION public.register_company(
    p_company_identification text, p_business_name text, p_email text, p_password_hash text,
    p_type_code text, p_identification text, p_first_name text, p_last_name text,
    p_middle_name text DEFAULT NULL, p_person_phone text DEFAULT NULL,
    p_username text DEFAULT NULL, p_establishment_code text DEFAULT '001',
    p_emission_point_code text DEFAULT '001'
) RETURNS TABLE (
    company_id uuid, company_branch_id uuid, company_emission_point_id uuid,
    person_id uuid, user_id uuid, profile_id uuid
)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
    login text := lower(btrim(p_email));
    actor text := left(login, 80);
    company_doc text := upper(translate(p_company_identification, ' -.', ''));
    -- Lista explícita para que nuevos permisos del catálogo no se concedan por accidente.
    admin_codes constant text[] := ARRAY[
        'company.read', 'company.update',
        'user.read', 'user.create', 'user.update', 'user.deactivate',
        'profile.read', 'profile.create', 'profile.update', 'profile.assign', 'profile.revoke',
        'permission.read', 'permission.assign',
        'client.read', 'client.create', 'client.update', 'client.deactivate', 'client.reactivate'
    ];
BEGIN
    IF nullif(company_doc, '') IS NULL OR nullif(btrim(p_business_name), '') IS NULL THEN
        RAISE EXCEPTION 'La empresa requiere identificación y razón social' USING ERRCODE = 'N1001';
    END IF;
    IF (SELECT count(*) FROM public.permission pm WHERE pm.code = ANY(admin_codes))
        <> cardinality(admin_codes) THEN
        RAISE EXCEPTION 'Catálogo inicial de permisos incompleto' USING ERRCODE = 'N4003';
    END IF;

    SELECT r.person_id INTO person_id FROM nicole_private.resolve_or_create_person(
        p_type_code, p_identification, 'N', actor, NULL, p_first_name, p_middle_name,
        p_last_name, p_person_phone => p_person_phone, p_for_user => true
    ) r;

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

    user_id := nicole_private.insert_user(person_id, company_id, profile_id, login,
                                          p_password_hash, p_username, actor);
    RETURN NEXT;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.register_company FROM PUBLIC;

CREATE OR REPLACE FUNCTION public.create_user(
    p_user_id uuid, p_company_id uuid, p_profile_id uuid, p_target_profile_id uuid,
    p_email text, p_password_hash text, p_type_code text, p_identification text,
    p_first_name text DEFAULT NULL, p_last_name text DEFAULT NULL,
    p_middle_name text DEFAULT NULL, p_person_phone text DEFAULT NULL, p_username text DEFAULT NULL
) RETURNS TABLE (user_id uuid, person_id uuid)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
BEGIN
    PERFORM nicole_private.require_permission(p_user_id, p_company_id, p_profile_id, 'user.create');
    PERFORM nicole_private.require_permission(p_user_id, p_company_id, p_profile_id, 'profile.assign');
    SELECT r.person_id INTO person_id FROM nicole_private.resolve_or_create_person(
        p_type_code, p_identification, 'N', p_user_id::text, p_user_id,
        p_first_name, p_middle_name, p_last_name, p_person_phone => p_person_phone, p_for_user => true
    ) r;
    user_id := nicole_private.insert_user(person_id, p_company_id, p_target_profile_id,
                                          p_email, p_password_hash, p_username, p_user_id::text);
    RETURN NEXT;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.create_user FROM PUBLIC;
