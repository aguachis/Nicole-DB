-- Ejecutar como propietario de las tablas. Solo el backend conoce el contexto de sesión.
CREATE SCHEMA IF NOT EXISTS nicole_private;
REVOKE ALL ON SCHEMA nicole_private FROM PUBLIC;

-- El bloqueo temporal vence por sí solo. El bloqueo administrativo exige una acción explícita.
CREATE OR REPLACE VIEW nicole_private.active_accounts AS
SELECT user_id, email, must_update
FROM public.app_user
WHERE status = 'A' AND NOT is_blocked
  AND email_verified_at IS NOT NULL AND NOT requires_new_password
  AND (locked_until IS NULL OR locked_until <= statement_timestamp());

-- Una cuenta puede tener varios perfiles por empresa. Cada fila es una sesión elegible.
CREATE OR REPLACE VIEW nicole_private.active_user_profiles AS
SELECT u.user_id, c.company_id, c.business_name, pr.profile_id, pr.name AS profile_name
FROM nicole_private.active_accounts u
JOIN public.user_company uc ON uc.user_id = u.user_id
JOIN public.company c ON c.company_id = uc.company_id
-- El registro crea la asignación inicial, pero solo una aprobación la hace elegible.
JOIN public.company_approval approval ON approval.company_id = c.company_id
JOIN public.person person ON (person.company_id, person.person_id) = (uc.company_id, uc.person_id)
    AND person.person_type = 'N' AND person.status = 'A'
JOIN public.user_profile up ON (up.user_id, up.company_id) = (uc.user_id, uc.company_id)
JOIN public.profile pr ON (pr.profile_id, pr.company_id) = (up.profile_id, up.company_id)
WHERE uc.status = 'A' AND NOT uc.is_blocked
  AND c.status = 'A' AND up.status = 'A' AND pr.status = 'A';

-- La vigencia de la cuenta y los plazos son independientes del acceso a una empresa.
CREATE OR REPLACE VIEW nicole_private.live_sessions AS
SELECT s.user_session_id, s.user_id, s.session_scope, s.company_id, s.profile_id,
       s.token_hash, s.expires_at, a.must_update, s.profile_withdrawn
FROM public.user_session s
JOIN nicole_private.active_accounts a USING (user_id)
WHERE s.revoked_at IS NULL
  AND s.created_at <= clock_timestamp()::timestamptz(3)
  AND s.expires_at > clock_timestamp()
  AND coalesce(s.last_seen_at, s.created_at) + interval '30 minutes' > clock_timestamp();

CREATE OR REPLACE VIEW nicole_private.active_sessions AS
SELECT s.* FROM nicole_private.live_sessions s
WHERE NOT s.profile_withdrawn AND (s.session_scope = 'PERSONAL' OR EXISTS (
    SELECT FROM nicole_private.active_user_profiles p
    WHERE (p.user_id, p.company_id, p.profile_id) = (s.user_id, s.company_id, s.profile_id)
));

-- Aunque se vuelva a conceder el perfil antes de la siguiente petición, la credencial
-- retirada solo permite rotar a PERSONAL o cerrar. La baja del vínculo revoca la sesión.
CREATE OR REPLACE FUNCTION nicole_private.withdraw_session_profile()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
    affected_user uuid;
BEGIN
    IF TG_TABLE_NAME = 'user_profile' THEN affected_user := OLD.user_id; END IF;
    UPDATE public.user_session s SET profile_withdrawn = true
    WHERE s.profile_id = OLD.profile_id AND (affected_user IS NULL OR s.user_id = affected_user)
      AND s.revoked_at IS NULL AND NOT s.profile_withdrawn;
    RETURN NULL;
END;
$$;
REVOKE EXECUTE ON FUNCTION nicole_private.withdraw_session_profile FROM PUBLIC;

CREATE TRIGGER withdraw_assigned_profile
AFTER UPDATE OF status ON public.user_profile
FOR EACH ROW WHEN (OLD.status = 'A' AND NEW.status <> 'A')
EXECUTE FUNCTION nicole_private.withdraw_session_profile();

CREATE TRIGGER withdraw_disabled_profile
AFTER UPDATE OF status ON public.profile
FOR EACH ROW WHEN (OLD.status = 'A' AND NEW.status <> 'A')
EXECUTE FUNCTION nicole_private.withdraw_session_profile();

-- Las FK comprueban pertenencia. También se exige vigencia al escribir el par directamente.
CREATE OR REPLACE FUNCTION nicole_private.check_session_assignment()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
BEGIN
    PERFORM FROM nicole_private.active_user_profiles p
    WHERE (p.user_id, p.company_id, p.profile_id) = (NEW.user_id, NEW.company_id, NEW.profile_id)
    FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Asignación de sesión no vigente' USING ERRCODE = '23503';
    END IF;
    RETURN NULL;
END;
$$;
REVOKE EXECUTE ON FUNCTION nicole_private.check_session_assignment FROM PUBLIC;

CREATE TRIGGER check_session_assignment
AFTER INSERT OR UPDATE OF user_id, session_scope, company_id, profile_id ON public.user_session
FOR EACH ROW WHEN (NEW.session_scope = 'COMPANY' AND NEW.revoked_at IS NULL)
EXECUTE FUNCTION nicole_private.check_session_assignment();

-- La plataforma tiene su propio catálogo y no usa asignaciones a perfiles empresariales.
CREATE OR REPLACE VIEW nicole_private.active_platform_permissions AS
SELECT ur.user_id, rp.permission_code
FROM public.user_platform_role ur
JOIN public.platform_role r USING (role_code)
JOIN public.platform_role_permission rp USING (role_code)
JOIN public.platform_permission pm USING (permission_code)
WHERE ur.status = 'A' AND r.status = 'A' AND rp.status = 'A' AND pm.status = 'A'
  AND r.role_code = 'SUPERADMIN';

CREATE OR REPLACE VIEW nicole_private.active_profile_permissions AS
SELECT pp.profile_id, pm.code
FROM public.profile_permission pp JOIN public.permission pm USING (permission_id)
JOIN public.profile pr USING (profile_id)
JOIN public.company c USING (company_id)
WHERE pp.status = 'A' AND pm.status = 'A'
  AND (c.setup_completed_at IS NULL) = (pm.code = 'company.setup');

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
        FROM nicole_private.active_sessions s
        JOIN nicole_private.active_profile_permissions pm USING (profile_id)
        WHERE s.user_id = p_user_id AND s.company_id = p_company_id AND s.profile_id = p_profile_id
          AND s.session_scope = 'COMPANY' AND NOT s.must_update AND pm.code = p_code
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
