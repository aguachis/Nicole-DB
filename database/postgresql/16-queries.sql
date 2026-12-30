-- Lecturas empresariales. Se comprueba el contexto antes de buscar el identificador solicitado.
CREATE OR REPLACE FUNCTION public.list_clients(
    p_user_id uuid, p_company_id uuid, p_profile_id uuid,
    p_search text DEFAULT NULL, p_status text DEFAULT 'A',
    p_page integer DEFAULT 1, p_page_size integer DEFAULT 25
) RETURNS TABLE (
    client_id uuid, person_id uuid, legal_name varchar, trade_name varchar, identification varchar,
    email varchar, phone varchar, status char, created_at timestamptz, total_count bigint
)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
    term text := nullif(lower(btrim(p_search)), '');
    document text := nullif(upper(translate(term, ' -.', '')), '');
BEGIN
    PERFORM nicole_private.require_permission(p_user_id, p_company_id, p_profile_id, 'client.read');
    IF p_page IS NULL OR p_page < 1 OR p_page_size IS NULL OR p_page_size NOT BETWEEN 1 AND 100
       OR p_status NOT IN ('A','I') THEN
        RAISE EXCEPTION 'Paginación o estado inválido' USING ERRCODE = 'N1001';
    END IF;

    RETURN QUERY
    SELECT c.client_id, c.person_id, p.legal_name, p.trade_name, i.identification,
           c.email, c.phone, c.status, c.created_at, count(*) OVER ()
    FROM public.client c
    JOIN public.person p USING (company_id, person_id)
    JOIN public.person_identification i ON (i.company_id, i.person_id, i.person_identification_id)
        = (c.company_id, c.person_id, c.default_billing_identification_id)
    WHERE c.company_id = p_company_id AND (p_status IS NULL OR c.status = p_status)
      AND (term IS NULL OR strpos(lower(p.legal_name), term) > 0 OR strpos(lower(p.trade_name), term) > 0
           OR strpos(lower(c.email), term) > 0 OR strpos(c.phone, term) > 0
           OR EXISTS (SELECT FROM public.person_identification d
                      WHERE (d.company_id, d.person_id) = (c.company_id, c.person_id)
                        AND strpos(d.normalized_identification, document) > 0))
    ORDER BY c.created_at DESC, c.client_id DESC
    LIMIT p_page_size OFFSET (p_page::bigint - 1) * p_page_size;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.list_clients FROM PUBLIC;

CREATE OR REPLACE FUNCTION public.get_client(
    p_user_id uuid, p_company_id uuid, p_profile_id uuid, p_client_id uuid
) RETURNS TABLE (
    client_id uuid, company_id uuid, person_id uuid, person_type char, first_name varchar,
    middle_name varchar, last_name varchar, legal_name varchar, trade_name varchar,
    default_billing_identification_id bigint, identification_type_code varchar, identification varchar,
    billing_address varchar, phone varchar, email varchar, credit_limit numeric, payment_term_days smallint,
    accounts_receivable varchar, status char, remarks varchar, created_at timestamptz, updated_at timestamptz
)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
BEGIN
    PERFORM nicole_private.require_permission(p_user_id, p_company_id, p_profile_id, 'client.read');
    RETURN QUERY
    SELECT c.client_id, c.company_id, c.person_id, p.person_type, p.first_name,
           p.middle_name, p.last_name, p.legal_name, p.trade_name,
           c.default_billing_identification_id, t.code, i.identification, c.billing_address, c.phone,
           c.email, c.credit_limit, c.payment_term_days, c.accounts_receivable, c.status, c.remarks,
           c.created_at, c.updated_at
    FROM public.client c
    JOIN public.person p USING (company_id, person_id)
    JOIN public.person_identification i ON (i.company_id, i.person_id, i.person_identification_id)
        = (c.company_id, c.person_id, c.default_billing_identification_id)
    JOIN public.identification_type t USING (identification_type_id)
    WHERE c.company_id = p_company_id AND c.client_id = p_client_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.get_client FROM PUBLIC;

-- Nombres y asignaciones locales, independientemente del estado de la cuenta global.
CREATE OR REPLACE VIEW nicole_private.company_members AS
SELECT uc.company_id, uc.user_id, uc.person_id, p.legal_name, p.first_name, p.middle_name,
       p.last_name, uc.status, uc.is_blocked, uc.access_reason, uc.created_at, uc.updated_at,
       coalesce((
           SELECT jsonb_agg(jsonb_build_object('profile_id', pr.profile_id, 'name', pr.name,
                                              'status', pr.status) ORDER BY pr.name, pr.profile_id)
           FROM public.user_profile up JOIN public.profile pr USING (company_id, profile_id)
           WHERE (up.company_id, up.user_id) = (uc.company_id, uc.user_id) AND up.status = 'A'
       ), '[]'::jsonb) AS profiles
FROM public.user_company uc JOIN public.person p USING (company_id, person_id);

CREATE OR REPLACE FUNCTION public.list_company_members(
    p_user_id uuid, p_company_id uuid, p_profile_id uuid
) RETURNS TABLE (user_id uuid, person_id uuid, legal_name varchar, status char, is_blocked boolean, profiles jsonb)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
BEGIN
    PERFORM nicole_private.require_permission(p_user_id, p_company_id, p_profile_id, 'user.read');
    RETURN QUERY SELECT m.user_id, m.person_id, m.legal_name, m.status, m.is_blocked, m.profiles
    FROM nicole_private.company_members m WHERE m.company_id = p_company_id
    ORDER BY m.legal_name, m.user_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.list_company_members FROM PUBLIC;

CREATE OR REPLACE FUNCTION public.get_company_member(
    p_user_id uuid, p_company_id uuid, p_profile_id uuid, p_target_user_id uuid
) RETURNS TABLE (
    user_id uuid, person_id uuid, legal_name varchar, first_name varchar, middle_name varchar, last_name varchar,
    status char, is_blocked boolean, access_reason varchar, created_at timestamptz, updated_at timestamptz, profiles jsonb
)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
BEGIN
    PERFORM nicole_private.require_permission(p_user_id, p_company_id, p_profile_id, 'user.read');
    RETURN QUERY SELECT m.user_id, m.person_id, m.legal_name, m.first_name, m.middle_name, m.last_name,
                        m.status, m.is_blocked, m.access_reason, m.created_at, m.updated_at, m.profiles
    FROM nicole_private.company_members m WHERE m.company_id = p_company_id AND m.user_id = p_target_user_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.get_company_member FROM PUBLIC;

CREATE OR REPLACE FUNCTION public.list_profiles(
    p_user_id uuid, p_company_id uuid, p_profile_id uuid
) RETURNS TABLE (profile_id uuid, name varchar, description varchar, status char)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
BEGIN
    PERFORM nicole_private.require_permission(p_user_id, p_company_id, p_profile_id, 'profile.read');
    RETURN QUERY SELECT pr.profile_id, pr.name, pr.description, pr.status
    FROM public.profile pr WHERE pr.company_id = p_company_id ORDER BY pr.name, pr.profile_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.list_profiles FROM PUBLIC;

CREATE OR REPLACE FUNCTION public.get_profile(
    p_user_id uuid, p_company_id uuid, p_profile_id uuid, p_target_profile_id uuid
) RETURNS TABLE (
    profile_id uuid, name varchar, description varchar, status char,
    created_at timestamptz, updated_at timestamptz, assignment_count bigint
)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
BEGIN
    PERFORM nicole_private.require_permission(p_user_id, p_company_id, p_profile_id, 'profile.read');
    RETURN QUERY SELECT pr.profile_id, pr.name, pr.description, pr.status, pr.created_at, pr.updated_at,
        (SELECT count(*) FROM public.user_profile up
         WHERE (up.company_id, up.profile_id) = (pr.company_id, pr.profile_id) AND up.status = 'A')
    FROM public.profile pr WHERE pr.company_id = p_company_id AND pr.profile_id = p_target_profile_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.get_profile FROM PUBLIC;

-- Sin destino se obtiene el catálogo. Con destino, la asignación puede diferir del permiso efectivo.
CREATE OR REPLACE FUNCTION public.list_permissions(
    p_user_id uuid, p_company_id uuid, p_profile_id uuid, p_target_profile_id uuid DEFAULT NULL
) RETURNS TABLE (
    permission_id uuid, code varchar, name varchar, description varchar, module_code varchar,
    status char, assigned boolean, effective boolean
)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
BEGIN
    PERFORM nicole_private.require_permission(p_user_id, p_company_id, p_profile_id, 'permission.read');
    RETURN QUERY
    SELECT pm.permission_id, pm.code, pm.name, pm.description, pm.module_code, pm.status,
           CASE WHEN pr.profile_id IS NOT NULL THEN pp.status IS NOT DISTINCT FROM 'A' END,
           CASE WHEN pr.profile_id IS NOT NULL THEN pr.status = 'A' AND ap.code IS NOT NULL END
    FROM public.permission pm
    LEFT JOIN public.profile pr ON pr.company_id = p_company_id AND pr.profile_id = p_target_profile_id
    LEFT JOIN public.profile_permission pp ON pp.profile_id = pr.profile_id AND pp.permission_id = pm.permission_id
    LEFT JOIN nicole_private.active_profile_permissions ap ON ap.profile_id = pr.profile_id AND ap.code = pm.code
    WHERE p_target_profile_id IS NULL OR pr.profile_id IS NOT NULL
    ORDER BY pm.module_code, pm.code;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.list_permissions FROM PUBLIC;
