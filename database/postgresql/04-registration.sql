-- La contraseña ya debe llegar como hash calculado por el backend.
CREATE OR REPLACE FUNCTION nicole_private.insert_account(
    p_first_name text, p_middle_name text, p_last_name text,
    p_email text, p_password_hash text, p_actor text, p_must_update boolean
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
    IF nullif(btrim(p_first_name), '') IS NULL OR nullif(btrim(p_last_name), '') IS NULL THEN
        RAISE EXCEPTION 'Se requieren nombre y apellido de la cuenta' USING ERRCODE = 'N1001';
    END IF;
    INSERT INTO public.app_user (first_name, middle_name, last_name, email, password_hash, created_by, must_update)
    VALUES (btrim(p_first_name), nullif(btrim(p_middle_name), ''), btrim(p_last_name), login, p_password_hash,
            p_actor, p_must_update)
    RETURNING user_id INTO new_user;
    RETURN new_user;
END;
$$;
REVOKE EXECUTE ON FUNCTION nicole_private.insert_account FROM PUBLIC;

-- La fila de user_company serializa asignaciones y revocaciones en esta empresa.
CREATE OR REPLACE FUNCTION nicole_private.assign_company_profile(
    p_user_id uuid, p_company_id uuid, p_profile_id uuid, p_person_id uuid, p_actor text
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
    PERFORM FROM public.person
    WHERE company_id = p_company_id AND person_id = p_person_id AND status = 'A' AND person_type = 'N' FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Se requiere una persona natural activa de la empresa' USING ERRCODE = 'N4003';
    END IF;
    INSERT INTO public.user_company (user_id, company_id, person_id, created_by)
    VALUES (p_user_id, p_company_id, p_person_id, p_actor)
    ON CONFLICT (user_id, company_id) DO NOTHING;
    SELECT * INTO STRICT membership FROM public.user_company
    WHERE user_id = p_user_id AND company_id = p_company_id FOR UPDATE;
    IF membership.person_id <> p_person_id THEN
        RAISE EXCEPTION 'La cuenta ya tiene otra ficha en esta empresa' USING ERRCODE = 'N4003';
    END IF;
    IF membership.is_blocked THEN
        RAISE EXCEPTION 'Acceso bloqueado en esta empresa' USING ERRCODE = 'N3001';
    END IF;
    IF membership.status <> 'A' THEN
        UPDATE public.user_company
        SET status = 'A', access_reason = NULL, updated_by = p_actor, updated_at = statement_timestamp()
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

-- El índice único impide dos matrices. Comprobar la existencia al final permite
-- crear primero la empresa o trasladar la condición de matriz entre sucursales.
CREATE OR REPLACE FUNCTION nicole_private.require_main_branch()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
    target_company uuid := CASE WHEN TG_TABLE_NAME = 'company' THEN NEW.company_id ELSE OLD.company_id END;
BEGIN
    IF EXISTS (SELECT FROM public.company WHERE company_id = target_company)
       AND NOT EXISTS (SELECT FROM public.company_branch
                       WHERE company_id = target_company AND is_main AND status = 'A') THEN
        RAISE EXCEPTION 'La empresa requiere una sucursal matriz activa'
            USING ERRCODE = '23514', CONSTRAINT = TG_NAME;
    END IF;
    RETURN NULL;
END;
$$;
REVOKE EXECUTE ON FUNCTION nicole_private.require_main_branch FROM PUBLIC;

CREATE CONSTRAINT TRIGGER company_requires_main_branch
AFTER INSERT OR UPDATE OF company_id ON public.company
DEFERRABLE INITIALLY DEFERRED
FOR EACH ROW EXECUTE FUNCTION nicole_private.require_main_branch();

CREATE CONSTRAINT TRIGGER company_branch_keep_main
AFTER UPDATE OF is_main, company_id, status OR DELETE ON public.company_branch
DEFERRABLE INITIALLY DEFERRED
FOR EACH ROW WHEN (OLD.is_main) EXECUTE FUNCTION nicole_private.require_main_branch();

-- El alta inicial también crea la empresa mientras el correo está pendiente de verificación.
CREATE OR REPLACE FUNCTION nicole_private.insert_company(
    p_user_id uuid, p_company_identification text, p_business_name text,
    p_establishment_code text DEFAULT '001', p_emission_point_code text DEFAULT '001',
    p_type_code text DEFAULT NULL, p_identification text DEFAULT NULL
) RETURNS TABLE (
    company_id uuid, company_branch_id uuid, company_emission_point_id uuid,
    person_id uuid, user_id uuid, profile_id uuid
)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
    account record;
    local_person uuid;
    new_company uuid;
    actor text := p_user_id::text;
    company_doc text := translate(p_company_identification, ' -.', '');
    -- Lista explícita para que nuevos permisos del catálogo no se concedan por accidente.
    admin_codes constant text[] := ARRAY[
        'company.read', 'company.update', 'company.setup',
        'company.access.assign', 'company.access.revoke',
        'user.read', 'user.create', 'user.update', 'user.deactivate',
        'profile.read', 'profile.create', 'profile.update', 'profile.assign', 'profile.revoke',
        'profile.delegation.manage',
        'permission.read', 'permission.assign',
        'person.update',
        'client.read', 'client.create', 'client.update', 'client.deactivate', 'client.reactivate'
    ];
BEGIN
    IF company_doc IS NULL OR company_doc !~ '^[0-9]{13}$'
       OR p_business_name IS NULL OR p_business_name !~ '[^[:space:]]' THEN
        RAISE EXCEPTION 'La empresa requiere un RUC de 13 dígitos y razón social' USING ERRCODE = 'N1001';
    END IF;
    IF p_establishment_code !~ '^[0-9]{3}$' OR p_emission_point_code !~ '^[0-9]{3}$' THEN
        RAISE EXCEPTION 'Los códigos del establecimiento y del punto requieren tres dígitos' USING ERRCODE = 'N1001';
    END IF;
    IF (SELECT count(*) FROM public.permission pm WHERE pm.code = ANY(admin_codes)
        AND (pm.code <> 'company.setup' OR pm.status = 'A')) <> cardinality(admin_codes) THEN
        RAISE EXCEPTION 'Catálogo inicial de permisos incompleto' USING ERRCODE = 'N4003';
    END IF;

    SELECT u.user_id, u.email, u.first_name, u.middle_name, u.last_name INTO account
    FROM public.app_user u
    WHERE u.user_id = p_user_id AND u.status = 'A' FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Cuenta no disponible para el registro' USING ERRCODE = 'N3001';
    END IF;
    user_id := account.user_id;
    INSERT INTO public.company AS c (identification, business_name, email, created_by)
    VALUES (company_doc, btrim(p_business_name), account.email, actor)
    RETURNING c.company_id INTO new_company;
    company_id := new_company;

    -- La empresa adicional puede comenzar solo con RUC y razón social.
    -- No buscar documentos del titular en sus demás empresas.
    IF p_type_code IS NULL AND p_identification IS NULL THEN
        INSERT INTO public.person AS p (company_id, person_type, first_name, middle_name, last_name, legal_name, created_by)
        VALUES (company_id, 'N', account.first_name, account.middle_name, account.last_name,
                concat_ws(' ', account.first_name, account.middle_name, account.last_name), actor)
        RETURNING p.person_id INTO local_person;
    ELSE
        SELECT r.person_id INTO STRICT local_person FROM nicole_private.resolve_or_create_person(
            company_id, p_type_code, p_identification, 'N', actor, p_user_id,
            account.first_name, account.middle_name, account.last_name, p_for_user => true
        ) r;
    END IF;
    person_id := local_person;
    UPDATE public.company AS c SET representative_id = local_person WHERE c.company_id = new_company;

    INSERT INTO public.company_branch AS b (company_id, establishment_code, branch_name, is_main, email, created_by)
    VALUES (company_id, coalesce(p_establishment_code, '001'), 'Matriz', true, account.email, actor)
    RETURNING b.company_branch_id INTO company_branch_id;

    INSERT INTO public.company_emission_point AS ep (company_branch_id, emission_point_code, name, created_by)
    VALUES (company_branch_id, coalesce(p_emission_point_code, '001'),
            'Punto de emisión principal', actor)
    RETURNING ep.company_emission_point_id INTO company_emission_point_id;

    INSERT INTO public.profile AS pr (company_id, name, description, created_by)
    VALUES (company_id, 'ADMIN', 'Perfil administrador inicial de la empresa', actor)
    RETURNING pr.profile_id INTO profile_id;

    INSERT INTO public.profile_permission (profile_id, permission_id, created_by)
    SELECT profile_id, pm.permission_id, actor
    FROM public.permission pm WHERE pm.code = ANY(admin_codes) AND pm.status = 'A';

    PERFORM nicole_private.assign_company_profile(user_id, company_id, profile_id, person_id, actor);
    RETURN NEXT;
END;
$$;
REVOKE EXECUTE ON FUNCTION nicole_private.insert_company FROM PUBLIC;

-- Las empresas posteriores requieren una cuenta habilitada con correo verificado.
CREATE OR REPLACE FUNCTION public.register_company_for_user(
    p_user_id uuid, p_company_identification text, p_business_name text,
    p_establishment_code text DEFAULT '001', p_emission_point_code text DEFAULT '001',
    p_type_code text DEFAULT NULL, p_identification text DEFAULT NULL
) RETURNS TABLE (
    company_id uuid, company_branch_id uuid, company_emission_point_id uuid,
    person_id uuid, user_id uuid, profile_id uuid
)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
BEGIN
    PERFORM FROM nicole_private.active_accounts u WHERE u.user_id = p_user_id AND NOT u.must_update FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Cuenta no disponible para el registro' USING ERRCODE = 'N3001';
    END IF;
    RETURN QUERY SELECT * FROM nicole_private.insert_company(
        p_user_id, p_company_identification, p_business_name, p_establishment_code, p_emission_point_code,
        p_type_code, p_identification);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.register_company_for_user FROM PUBLIC;

CREATE OR REPLACE FUNCTION public.register_company(
    p_company_identification text, p_business_name text, p_email text, p_password_hash text,
    p_type_code text, p_identification text, p_first_name text, p_last_name text,
    p_middle_name text DEFAULT NULL,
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
    IF p_type_code IS NULL OR p_identification IS NULL THEN
        RAISE EXCEPTION 'Se requiere la identificación del titular' USING ERRCODE = 'N1001';
    END IF;
    new_user := nicole_private.insert_account(p_first_name, p_middle_name, p_last_name, p_email, p_password_hash,
                                              actor, p_must_update => false);
    RETURN QUERY SELECT * FROM nicole_private.insert_company(
        new_user, p_company_identification, p_business_name, p_establishment_code, p_emission_point_code,
        p_type_code, p_identification
    );
END;
$$;
REVOKE EXECUTE ON FUNCTION public.register_company FROM PUBLIC;

-- Comprueba la matriz local de delegaciones para el perfil origen y destino de la misma empresa.
-- Sirve tanto para la acción activa como para revalidar al responsable antes de aceptar.
CREATE OR REPLACE FUNCTION nicole_private.check_profile_delegation(
    p_company_id uuid, p_grantor_profile_id uuid, p_target_profile_id uuid
) RETURNS void
LANGUAGE plpgsql STABLE SET search_path = pg_catalog, pg_temp
AS $$
BEGIN
    IF NOT EXISTS (
        SELECT FROM public.profile_delegation d
        JOIN public.profile gp ON (gp.profile_id, gp.company_id) = (d.grantor_profile_id, d.company_id)
        JOIN public.profile tp ON (tp.profile_id, tp.company_id) = (d.target_profile_id, d.company_id)
        WHERE d.company_id = p_company_id
          AND d.grantor_profile_id = p_grantor_profile_id
          AND d.target_profile_id = p_target_profile_id
          AND d.status = 'A' AND gp.status = 'A' AND tp.status = 'A'
    ) THEN
        RAISE EXCEPTION 'El perfil origen no tiene delegación vigente para el perfil destino' USING ERRCODE = 'N3001';
    END IF;
END;
$$;
REVOKE EXECUTE ON FUNCTION nicole_private.check_profile_delegation FROM PUBLIC;

-- Las incorporaciones requieren invitación aceptada (14-invitations.sql).
-- create_user se retira de public para impedir altas directas sin consentimiento.
