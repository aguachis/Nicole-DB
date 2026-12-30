-- Bloque 6.3: matriz de delegaciones, asignación/retiro individual de perfiles,
-- invitaciones con consentimiento explícito y notificaciones internas.

-- =============================================================================
-- 1. Matriz de delegaciones (nicole_api)
-- =============================================================================

CREATE OR REPLACE FUNCTION public.set_profile_delegation(
    p_user_id uuid, p_company_id uuid, p_profile_id uuid,
    p_grantor_profile_id uuid, p_target_profile_id uuid, p_enabled boolean
) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
    desired char(1);
    operation text;
BEGIN
    PERFORM nicole_private.require_permission(p_user_id, p_company_id, p_profile_id, 'profile.delegation.manage');
    IF p_grantor_profile_id IS NULL OR p_target_profile_id IS NULL OR p_enabled IS NULL THEN
        RAISE EXCEPTION 'Indique los perfiles y el estado de la delegación' USING ERRCODE = 'N1001';
    END IF;
    IF (SELECT count(*) FROM public.profile
        WHERE company_id = p_company_id AND profile_id IN (p_grantor_profile_id, p_target_profile_id)
          AND (NOT p_enabled OR status = 'A'))
       <> (CASE WHEN p_grantor_profile_id = p_target_profile_id THEN 1 ELSE 2 END) THEN
        RAISE EXCEPTION 'Perfil no disponible en esta empresa' USING ERRCODE = 'N4003';
    END IF;

    -- Impide ampliar facultades otorgando delegación hacia un perfil con permisos que el actor no posee.
    IF p_enabled AND EXISTS (
        SELECT FROM public.profile_permission pp
        JOIN public.permission pm USING (permission_id)
        WHERE pp.profile_id = p_target_profile_id AND pp.status = 'A' AND pm.status = 'A'
          AND NOT public.has_effective_permission(p_user_id, p_company_id, p_profile_id, pm.code)
    ) THEN
        RAISE EXCEPTION 'No puede delegar permisos que su perfil activo no posee' USING ERRCODE = 'N3001';
    END IF;

    desired := CASE WHEN p_enabled THEN 'A' ELSE 'I' END;
    IF p_enabled THEN
        INSERT INTO public.profile_delegation (
            company_id, grantor_profile_id, target_profile_id, status, created_by
        ) VALUES (
            p_company_id, p_grantor_profile_id, p_target_profile_id, 'A', p_user_id::text
        )
        ON CONFLICT (grantor_profile_id, target_profile_id) DO UPDATE
            SET status = 'A', updated_by = p_user_id::text, updated_at = statement_timestamp()
            WHERE profile_delegation.status <> 'A'
        RETURNING CASE WHEN OLD.grantor_profile_id IS NULL THEN 'ASSIGN' ELSE 'REACTIVATE' END
            INTO operation;
        RETURN coalesce(operation, 'NOOP');
    ELSE
        UPDATE public.profile_delegation
        SET status = 'I', updated_by = p_user_id::text, updated_at = statement_timestamp()
        WHERE company_id = p_company_id
          AND grantor_profile_id = p_grantor_profile_id
          AND target_profile_id = p_target_profile_id
          AND status <> desired;
        IF NOT FOUND THEN RETURN 'NOOP'; END IF;
        RETURN 'REVOKE';
    END IF;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.set_profile_delegation FROM PUBLIC;

CREATE OR REPLACE FUNCTION public.list_profile_delegations(
    p_user_id uuid, p_company_id uuid, p_profile_id uuid,
    p_grantor_profile_id uuid DEFAULT NULL
) RETURNS TABLE (
    grantor_profile_id uuid, grantor_profile_name varchar,
    target_profile_id uuid, target_profile_name varchar, status char(1)
)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
BEGIN
    PERFORM nicole_private.require_permission(p_user_id, p_company_id, p_profile_id, 'profile.delegation.manage');
    RETURN QUERY
    SELECT d.grantor_profile_id, gp.name, d.target_profile_id, tp.name, d.status
    FROM public.profile_delegation d
    JOIN public.profile gp ON (gp.profile_id, gp.company_id) = (d.grantor_profile_id, d.company_id)
    JOIN public.profile tp ON (tp.profile_id, tp.company_id) = (d.target_profile_id, d.company_id)
    WHERE d.company_id = p_company_id
      AND d.status = 'A'
      AND (p_grantor_profile_id IS NULL OR d.grantor_profile_id = p_grantor_profile_id)
    ORDER BY gp.name, tp.name;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.list_profile_delegations FROM PUBLIC;

-- =============================================================================
-- 2. Asignación y retiro individual de perfiles (nicole_api)
-- =============================================================================

CREATE OR REPLACE FUNCTION public.assign_user_profile(
    p_user_id uuid, p_company_id uuid, p_profile_id uuid,
    p_target_user_id uuid, p_target_profile_id uuid
) RETURNS TABLE (action text, recipient_email text)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
    membership public.user_company%ROWTYPE;
    target_email text;
    target_profile_name text;
    op text;
BEGIN
    PERFORM nicole_private.require_permission(p_user_id, p_company_id, p_profile_id, 'profile.assign');
    IF p_target_user_id IS NULL OR p_target_profile_id IS NULL THEN
        RAISE EXCEPTION 'Indique el usuario y el perfil destino' USING ERRCODE = 'N1001';
    END IF;
    IF p_user_id = p_target_user_id THEN
        RAISE EXCEPTION 'No puede autoasignarse perfiles' USING ERRCODE = 'N3001';
    END IF;
    PERFORM nicole_private.check_profile_delegation(p_company_id, p_profile_id, p_target_profile_id);

    SELECT * INTO membership FROM public.user_company
    WHERE user_id = p_target_user_id AND company_id = p_company_id FOR UPDATE;
    IF NOT FOUND OR membership.status <> 'A' THEN
        RAISE EXCEPTION 'El usuario no tiene un vínculo activo en esta empresa; requiere invitación' USING ERRCODE = 'N4003';
    ELSIF membership.is_blocked THEN
        RAISE EXCEPTION 'El acceso del usuario está bloqueado en esta empresa' USING ERRCODE = 'N3001';
    END IF;

    SELECT u.email INTO target_email FROM public.app_user u
    WHERE u.user_id = p_target_user_id AND u.status = 'A';
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Cuenta no disponible' USING ERRCODE = 'N4003';
    END IF;

    SELECT pr.name INTO target_profile_name FROM public.profile pr
    WHERE pr.company_id = p_company_id AND pr.profile_id = p_target_profile_id AND pr.status = 'A'
    FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Perfil no disponible en esta empresa' USING ERRCODE = 'N4003';
    END IF;

    INSERT INTO public.user_profile (user_id, company_id, profile_id, created_by)
    VALUES (p_target_user_id, p_company_id, p_target_profile_id, p_user_id::text)
    ON CONFLICT (user_id, profile_id) DO UPDATE
        SET status = 'A', updated_by = p_user_id::text, updated_at = statement_timestamp()
        WHERE user_profile.status <> 'A'
    RETURNING CASE WHEN OLD.user_id IS NULL THEN 'ASSIGN' ELSE 'REACTIVATE' END INTO op;

    IF NOT FOUND THEN
        RETURN QUERY SELECT 'NOOP'::text, NULL::text;
        RETURN;
    END IF;

    INSERT INTO public.user_notification (user_id, company_id, notification_code, payload)
    VALUES (
        p_target_user_id, p_company_id, 'PROFILE_ASSIGNED',
        jsonb_build_object(
            'company_id', p_company_id,
            'profile_id', p_target_profile_id,
            'profile_name', target_profile_name
        )
    );
    RETURN QUERY SELECT op, target_email;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.assign_user_profile FROM PUBLIC;

-- Retira un único perfil sin desactivar el vínculo (incluso durante bloqueo o al perder el último perfil).
CREATE OR REPLACE FUNCTION public.revoke_user_profile(
    p_user_id uuid, p_company_id uuid, p_profile_id uuid,
    p_target_user_id uuid, p_target_profile_id uuid
) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
BEGIN
    PERFORM nicole_private.require_permission(p_user_id, p_company_id, p_profile_id, 'profile.revoke');
    IF p_target_user_id IS NULL OR p_target_profile_id IS NULL THEN
        RAISE EXCEPTION 'Indique el usuario y el perfil destino' USING ERRCODE = 'N1001';
    END IF;
    IF p_user_id = p_target_user_id THEN
        RAISE EXCEPTION 'No puede retirar sus propios perfiles' USING ERRCODE = 'N3001';
    END IF;

    UPDATE public.user_profile
    SET status = 'I', updated_by = p_user_id::text, updated_at = statement_timestamp()
    WHERE user_id = p_target_user_id AND company_id = p_company_id
      AND profile_id = p_target_profile_id AND status = 'A';
    IF NOT FOUND THEN RETURN 'NOOP'; END IF;
    RETURN 'REVOKE';
END;
$$;
REVOKE EXECUTE ON FUNCTION public.revoke_user_profile FROM PUBLIC;

-- =============================================================================
-- 3. Invitaciones con vigencia de 7 días y consentimiento explícito
-- =============================================================================

CREATE OR REPLACE FUNCTION nicole_private.record_invitation_history(
    p_company_id uuid, p_invitation_id uuid, p_event_code text,
    p_actor_user_id uuid, p_actor_profile_id uuid, p_offered_profile_id uuid,
    p_invalidated_token_hash bytea, p_expires_at timestamptz, p_details jsonb DEFAULT NULL
) RETURNS void
LANGUAGE sql SET search_path = pg_catalog, pg_temp
AS $$
    INSERT INTO public.company_invitation_history (
        company_id, company_invitation_id, event_code, actor_user_id, actor_profile_id,
        offered_profile_id, invalidated_token_hash, expires_at, details
    ) VALUES (
        p_company_id, p_invitation_id, p_event_code, p_actor_user_id, p_actor_profile_id,
        p_offered_profile_id, p_invalidated_token_hash, p_expires_at, p_details
    );
$$;
REVOKE EXECUTE ON FUNCTION nicole_private.record_invitation_history FROM PUBLIC;

CREATE OR REPLACE FUNCTION public.create_company_invitation(
    p_user_id uuid, p_company_id uuid, p_profile_id uuid, p_target_profile_id uuid,
    p_email text, p_type_code text, p_identification text,
    p_first_name text, p_last_name text, p_token_hash bytea,
    p_middle_name text DEFAULT NULL
) RETURNS TABLE (
    company_invitation_id uuid, status varchar, expires_at timestamptz, duplicate boolean
)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
    clean_email text := lower(btrim(p_email));
    local_person uuid;
    existing_account uuid;
    existing_inv public.company_invitation%ROWTYPE;
    new_inv_id uuid;
    now_ts timestamptz(3) := clock_timestamp();
    expiry_ts timestamptz(3) := now_ts + interval '7 days';
BEGIN
    PERFORM nicole_private.require_permission(p_user_id, p_company_id, p_profile_id, 'user.create');
    PERFORM nicole_private.require_permission(p_user_id, p_company_id, p_profile_id, 'profile.assign');
    PERFORM nicole_private.check_profile_delegation(p_company_id, p_profile_id, p_target_profile_id);

    IF clean_email IS NULL OR clean_email !~ '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$'
       OR p_token_hash IS NULL OR octet_length(p_token_hash) <> 32 THEN
        RAISE EXCEPTION 'Correo o huella de invitación inválidos' USING ERRCODE = 'N1001';
    END IF;

    SELECT r.person_id INTO STRICT local_person FROM nicole_private.resolve_or_create_person(
        p_company_id, p_type_code, p_identification, 'N', p_user_id::text, p_user_id,
        p_first_name, p_middle_name, p_last_name, p_for_user => true
    ) r;

    -- Serializa invitaciones concurrentes para la misma persona en la empresa.
    PERFORM FROM public.person p WHERE p.company_id = p_company_id AND p.person_id = local_person FOR UPDATE;

    -- Si la persona local ya tiene vínculo activo (bloqueado o sin perfiles), no se permite otra vinculación.
    IF EXISTS (SELECT FROM public.user_company uc
               WHERE uc.company_id = p_company_id AND uc.person_id = local_person AND uc.status = 'A') THEN
        RAISE EXCEPTION 'La persona ya tiene un vínculo activo en esta empresa' USING ERRCODE = 'N4001';
    END IF;

    -- Si el correo corresponde a una cuenta ya vinculada activamente a otra ficha local, impedir discrepancia.
    SELECT u.user_id INTO existing_account FROM public.app_user u WHERE u.email = clean_email;
    IF existing_account IS NOT NULL AND EXISTS (
        SELECT FROM public.user_company uc
        WHERE uc.company_id = p_company_id AND uc.user_id = existing_account
          AND uc.person_id <> local_person AND uc.status = 'A'
    ) THEN
        RAISE EXCEPTION 'El correo no está disponible para esta ficha local' USING ERRCODE = 'N4002';
    END IF;

    -- Unicidad de invitación pendiente por empresa y persona.
    SELECT * INTO existing_inv FROM public.company_invitation i
    WHERE i.company_id = p_company_id AND i.person_id = local_person AND i.status = 'PENDING'
    FOR UPDATE;
    IF FOUND THEN
        IF existing_inv.expires_at > now_ts THEN
            RETURN QUERY SELECT existing_inv.company_invitation_id, existing_inv.status,
                                existing_inv.expires_at, true;
            RETURN;
        END IF;
        UPDATE public.company_invitation
        SET status = 'EXPIRED', resolved_at = now_ts, updated_at = now_ts
        WHERE company_invitation.company_invitation_id = existing_inv.company_invitation_id;
        PERFORM nicole_private.record_invitation_history(
            p_company_id, existing_inv.company_invitation_id, 'EXPIRED', NULL, NULL,
            existing_inv.offered_profile_id, existing_inv.token_hash, existing_inv.expires_at
        );
    END IF;

    INSERT INTO public.company_invitation AS ci (
        company_id, person_id, email, offered_profile_id,
        created_by_user_id, created_by_profile_id,
        responsible_user_id, responsible_profile_id,
        token_hash, status, created_at, sent_at, expires_at
    ) VALUES (
        p_company_id, local_person, clean_email, p_target_profile_id,
        p_user_id, p_profile_id, p_user_id, p_profile_id,
        p_token_hash, 'PENDING', now_ts, now_ts, expiry_ts
    ) RETURNING ci.company_invitation_id INTO new_inv_id;

    PERFORM nicole_private.record_invitation_history(
        p_company_id, new_inv_id, 'CREATED', p_user_id, p_profile_id,
        p_target_profile_id, NULL, expiry_ts
    );

    -- Si ya existe cuenta con ese correo, notificar también dentro de Nicole.
    IF existing_account IS NOT NULL THEN
        INSERT INTO public.user_notification (user_id, company_id, notification_code, payload)
        VALUES (
            existing_account, p_company_id, 'INVITATION_RECEIVED',
            jsonb_build_object(
                'company_invitation_id', new_inv_id,
                'company_id', p_company_id,
                'profile_id', p_target_profile_id,
                'expires_at', expiry_ts
            )
        );
    END IF;

    RETURN QUERY SELECT new_inv_id, 'PENDING'::varchar, expiry_ts, false;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.create_company_invitation FROM PUBLIC;

CREATE OR REPLACE FUNCTION public.resend_company_invitation(
    p_user_id uuid, p_company_id uuid, p_profile_id uuid,
    p_company_invitation_id uuid, p_new_token_hash bytea,
    p_new_target_profile_id uuid DEFAULT NULL
) RETURNS TABLE (company_invitation_id uuid, status varchar, expires_at timestamptz)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
    inv public.company_invitation%ROWTYPE;
    target_profile uuid;
    now_ts timestamptz(3) := clock_timestamp();
    new_expiry timestamptz(3) := now_ts + interval '7 days';
    profile_changed boolean;
BEGIN
    PERFORM nicole_private.require_permission(p_user_id, p_company_id, p_profile_id, 'user.create');
    PERFORM nicole_private.require_permission(p_user_id, p_company_id, p_profile_id, 'profile.assign');
    IF p_new_token_hash IS NULL OR octet_length(p_new_token_hash) <> 32 THEN
        RAISE EXCEPTION 'Huella de invitación inválida' USING ERRCODE = 'N1001';
    END IF;

    SELECT * INTO inv FROM public.company_invitation i
    WHERE i.company_id = p_company_id AND i.company_invitation_id = p_company_invitation_id
    FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Invitación no encontrada en esta empresa' USING ERRCODE = 'N2001';
    ELSIF inv.status <> 'PENDING' THEN
        RAISE EXCEPTION 'La invitación ya no está pendiente' USING ERRCODE = 'N4003';
    ELSIF inv.expires_at <= now_ts THEN
        UPDATE public.company_invitation
        SET status = 'EXPIRED', resolved_at = now_ts, updated_at = now_ts
        WHERE company_invitation.company_invitation_id = inv.company_invitation_id;
        PERFORM nicole_private.record_invitation_history(
            p_company_id, inv.company_invitation_id, 'EXPIRED', NULL, NULL,
            inv.offered_profile_id, inv.token_hash, inv.expires_at
        );
        RETURN QUERY SELECT inv.company_invitation_id, 'EXPIRED'::varchar, inv.expires_at;
        RETURN;
    END IF;

    target_profile := coalesce(p_new_target_profile_id, inv.offered_profile_id);
    PERFORM nicole_private.check_profile_delegation(p_company_id, p_profile_id, target_profile);
    profile_changed := target_profile <> inv.offered_profile_id;

    UPDATE public.company_invitation
    SET offered_profile_id = target_profile,
        responsible_user_id = p_user_id,
        responsible_profile_id = p_profile_id,
        token_hash = p_new_token_hash,
        sent_at = now_ts,
        expires_at = new_expiry,
        updated_at = now_ts
    WHERE company_invitation.company_invitation_id = inv.company_invitation_id;

    PERFORM nicole_private.record_invitation_history(
        p_company_id, inv.company_invitation_id,
        CASE WHEN profile_changed THEN 'PROFILE_CHANGED' ELSE 'RESENT' END,
        p_user_id, p_profile_id, target_profile, inv.token_hash, new_expiry,
        CASE WHEN profile_changed THEN jsonb_build_object('previous_profile_id', inv.offered_profile_id) END
    );

    RETURN QUERY SELECT inv.company_invitation_id, 'PENDING'::varchar, new_expiry;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.resend_company_invitation FROM PUBLIC;

CREATE OR REPLACE FUNCTION public.cancel_company_invitation(
    p_user_id uuid, p_company_id uuid, p_profile_id uuid,
    p_company_invitation_id uuid
) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
    inv public.company_invitation%ROWTYPE;
    now_ts timestamptz(3) := clock_timestamp();
BEGIN
    IF NOT public.has_effective_permission(p_user_id, p_company_id, p_profile_id, 'user.create')
       AND NOT public.has_effective_permission(p_user_id, p_company_id, p_profile_id, 'company.access.revoke') THEN
        RAISE EXCEPTION 'La sesión no está autorizada para cancelar invitaciones' USING ERRCODE = 'N3001';
    END IF;

    SELECT * INTO inv FROM public.company_invitation i
    WHERE i.company_id = p_company_id AND i.company_invitation_id = p_company_invitation_id
    FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Invitación no encontrada en esta empresa' USING ERRCODE = 'N2001';
    ELSIF inv.status = 'ACCEPTED' THEN
        RAISE EXCEPTION 'Una invitación aceptada requiere revocación de acceso' USING ERRCODE = 'N4003';
    ELSIF inv.status <> 'PENDING' THEN
        RETURN 'NOOP';
    ELSIF inv.expires_at <= now_ts THEN
        UPDATE public.company_invitation
        SET status = 'EXPIRED', resolved_at = now_ts, updated_at = now_ts
        WHERE company_invitation.company_invitation_id = inv.company_invitation_id;
        PERFORM nicole_private.record_invitation_history(
            p_company_id, inv.company_invitation_id, 'EXPIRED', NULL, NULL,
            inv.offered_profile_id, inv.token_hash, inv.expires_at
        );
        RETURN 'EXPIRED';
    END IF;

    UPDATE public.company_invitation
    SET status = 'CANCELLED', resolved_at = now_ts, resolved_by_user_id = p_user_id, updated_at = now_ts
    WHERE company_invitation.company_invitation_id = inv.company_invitation_id;
    PERFORM nicole_private.record_invitation_history(
        p_company_id, inv.company_invitation_id, 'CANCELLED', p_user_id, p_profile_id,
        inv.offered_profile_id, inv.token_hash, inv.expires_at
    );
    RETURN 'CANCELLED';
END;
$$;
REVOKE EXECUTE ON FUNCTION public.cancel_company_invitation FROM PUBLIC;

CREATE OR REPLACE FUNCTION public.list_company_invitations(
    p_user_id uuid, p_company_id uuid, p_profile_id uuid,
    p_status text DEFAULT NULL
) RETURNS TABLE (
    company_invitation_id uuid, person_id uuid, legal_name varchar, email varchar,
    offered_profile_id uuid, offered_profile_name varchar,
    created_by_user_id uuid, responsible_user_id uuid,
    status text, sent_at timestamptz, expires_at timestamptz, resolved_at timestamptz
)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
    now_ts timestamptz(3) := clock_timestamp();
BEGIN
    IF NOT public.has_effective_permission(p_user_id, p_company_id, p_profile_id, 'user.read')
       AND NOT public.has_effective_permission(p_user_id, p_company_id, p_profile_id, 'user.create') THEN
        RAISE EXCEPTION 'La sesión no está autorizada para consultar invitaciones' USING ERRCODE = 'N3001';
    END IF;
    RETURN QUERY
    SELECT i.company_invitation_id, i.person_id, p.legal_name, i.email,
           i.offered_profile_id, pr.name,
           i.created_by_user_id, i.responsible_user_id,
           CASE WHEN i.status = 'PENDING' AND i.expires_at <= now_ts THEN 'EXPIRED' ELSE i.status END::text AS effective_status,
           i.sent_at, i.expires_at, i.resolved_at
    FROM public.company_invitation i
    JOIN public.person p ON (p.company_id, p.person_id) = (i.company_id, i.person_id)
    JOIN public.profile pr ON (pr.profile_id, pr.company_id) = (i.offered_profile_id, i.company_id)
    WHERE i.company_id = p_company_id
      AND (p_status IS NULL OR
           (CASE WHEN i.status = 'PENDING' AND i.expires_at <= now_ts THEN 'EXPIRED' ELSE i.status END) = upper(btrim(p_status)))
    ORDER BY i.expires_at DESC, i.company_invitation_id DESC;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.list_company_invitations FROM PUBLIC;

-- =============================================================================
-- 4. Espacio personal del destinatario (nicole_auth)
-- =============================================================================

CREATE OR REPLACE FUNCTION public.list_my_invitations(p_session_hash bytea)
RETURNS TABLE (
    company_invitation_id uuid, company_id uuid, business_name varchar,
    profile_id uuid, profile_name varchar, expires_at timestamptz
)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
    viewer_email text;
    now_ts timestamptz(3) := clock_timestamp();
BEGIN
    SELECT u.email INTO viewer_email
    FROM nicole_private.active_sessions s
    JOIN public.app_user u USING (user_id)
    WHERE s.token_hash = p_session_hash;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Sesión inválida' USING ERRCODE = 'N3001';
    END IF;

    RETURN QUERY
    SELECT i.company_invitation_id, i.company_id, c.business_name,
           i.offered_profile_id, pr.name, i.expires_at
    FROM public.company_invitation i
    JOIN public.company c USING (company_id)
    JOIN public.profile pr ON (pr.profile_id, pr.company_id) = (i.offered_profile_id, i.company_id)
    WHERE i.email = viewer_email AND i.status = 'PENDING' AND i.expires_at > now_ts
    ORDER BY i.expires_at, i.company_invitation_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.list_my_invitations FROM PUBLIC;

CREATE OR REPLACE FUNCTION public.accept_company_invitation(
    p_token_hash bytea,
    p_session_hash bytea DEFAULT NULL,
    p_password_hash text DEFAULT NULL
) RETURNS TABLE (user_id uuid, company_id uuid, profile_id uuid, status text)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
    inv public.company_invitation%ROWTYPE;
    local_person public.person%ROWTYPE;
    viewer_user uuid;
    viewer_email text;
    target_user uuid;
    now_ts timestamptz(3) := clock_timestamp();
    auth_ok boolean;
BEGIN
    IF p_token_hash IS NULL OR octet_length(p_token_hash) <> 32 THEN
        RAISE EXCEPTION 'Enlace de invitación inválido' USING ERRCODE = 'N1001';
    END IF;

    SELECT * INTO inv FROM public.company_invitation i
    WHERE i.token_hash = p_token_hash
    FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Invitación no encontrada o enlace inválido' USING ERRCODE = 'N2001';
    ELSIF inv.status <> 'PENDING' THEN
        RAISE EXCEPTION 'La invitación ya no está pendiente' USING ERRCODE = 'N4003';
    ELSIF inv.expires_at <= now_ts THEN
        UPDATE public.company_invitation
        SET status = 'EXPIRED', resolved_at = now_ts, updated_at = now_ts
        WHERE company_invitation.company_invitation_id = inv.company_invitation_id;
        PERFORM nicole_private.record_invitation_history(
            inv.company_id, inv.company_invitation_id, 'EXPIRED', NULL, NULL,
            inv.offered_profile_id, inv.token_hash, inv.expires_at
        );
        RETURN QUERY SELECT NULL::uuid, inv.company_id, inv.offered_profile_id, 'EXPIRED'::text;
        RETURN;
    END IF;

    -- Revalidación offline del último responsable autorizado (no exige sesión abierta).
    SELECT EXISTS (
        SELECT 1
        FROM nicole_private.active_user_profiles aup
        JOIN public.company c ON c.company_id = aup.company_id
        WHERE aup.user_id = inv.responsible_user_id
          AND aup.company_id = inv.company_id
          AND aup.profile_id = inv.responsible_profile_id
          AND c.setup_completed_at IS NOT NULL
          AND (SELECT count(*)
               FROM public.profile_permission pp
               JOIN public.permission pm USING (permission_id)
               WHERE pp.profile_id = inv.responsible_profile_id
                 AND pp.status = 'A' AND pm.status = 'A'
                 AND pm.code IN ('user.create', 'profile.assign')) = 2
    ) INTO auth_ok;
    IF NOT auth_ok THEN
        RAISE EXCEPTION 'No es posible completar la invitación en este momento' USING ERRCODE = 'N3001';
    END IF;
    PERFORM nicole_private.check_profile_delegation(
        inv.company_id, inv.responsible_profile_id, inv.offered_profile_id
    );

    IF p_session_hash IS NOT NULL THEN
        SELECT s.user_id, u.email INTO viewer_user, viewer_email
        FROM nicole_private.active_sessions s
        JOIN public.app_user u USING (user_id)
        WHERE s.token_hash = p_session_hash;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'Sesión inválida' USING ERRCODE = 'N3001';
        ELSIF viewer_email <> inv.email THEN
            RAISE EXCEPTION 'La invitación no corresponde a la cuenta activa' USING ERRCODE = 'N4002';
        END IF;
        target_user := viewer_user;
    ELSE
        IF EXISTS (SELECT FROM public.app_user u WHERE u.email = inv.email) THEN
            RAISE EXCEPTION 'Inicie sesión con la cuenta existente para aceptar la invitación' USING ERRCODE = 'N4002';
        END IF;
        SELECT * INTO STRICT local_person FROM public.person p
        WHERE p.company_id = inv.company_id AND p.person_id = inv.person_id;
        target_user := nicole_private.insert_account(
            coalesce(local_person.first_name, local_person.legal_name),
            local_person.middle_name,
            coalesce(local_person.last_name, local_person.legal_name),
            inv.email, p_password_hash, inv.responsible_user_id::text, p_must_update => true
        );
    END IF;

    IF target_user IN (inv.responsible_user_id, inv.created_by_user_id) THEN
        RAISE EXCEPTION 'El responsable no puede aceptar su propia invitación' USING ERRCODE = 'N4002';
    END IF;

    -- Concede el vínculo y únicamente el perfil ofrecido de forma atómica.
    PERFORM nicole_private.assign_company_profile(
        target_user, inv.company_id, inv.offered_profile_id, inv.person_id, inv.responsible_user_id::text
    );

    UPDATE public.company_invitation
    SET status = 'ACCEPTED',
        resolved_at = now_ts,
        resolved_by_user_id = target_user,
        consent_evidence = jsonb_build_object(
            'accepted_at', now_ts,
            'mode', CASE WHEN p_session_hash IS NOT NULL THEN 'EXISTING_ACCOUNT' ELSE 'NEW_ACCOUNT' END,
            'responsible_user_id', inv.responsible_user_id,
            'responsible_profile_id', inv.responsible_profile_id
        ),
        updated_at = now_ts
    WHERE company_invitation.company_invitation_id = inv.company_invitation_id;

    PERFORM nicole_private.record_invitation_history(
        inv.company_id, inv.company_invitation_id, 'ACCEPTED',
        target_user, NULL, inv.offered_profile_id, inv.token_hash, inv.expires_at,
        jsonb_build_object('mode', CASE WHEN p_session_hash IS NOT NULL THEN 'EXISTING_ACCOUNT' ELSE 'NEW_ACCOUNT' END)
    );

    RETURN QUERY SELECT target_user, inv.company_id, inv.offered_profile_id, 'ACCEPTED'::text;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.accept_company_invitation FROM PUBLIC;

CREATE OR REPLACE FUNCTION public.reject_company_invitation(
    p_token_hash bytea,
    p_session_hash bytea DEFAULT NULL
) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
    inv public.company_invitation%ROWTYPE;
    viewer_user uuid;
    viewer_email text;
    now_ts timestamptz(3) := clock_timestamp();
BEGIN
    IF p_token_hash IS NULL OR octet_length(p_token_hash) <> 32 THEN
        RAISE EXCEPTION 'Enlace de invitación inválido' USING ERRCODE = 'N1001';
    END IF;

    SELECT * INTO inv FROM public.company_invitation i
    WHERE i.token_hash = p_token_hash
    FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Invitación no encontrada o enlace inválido' USING ERRCODE = 'N2001';
    END IF;

    IF p_session_hash IS NOT NULL THEN
        SELECT s.user_id, u.email INTO viewer_user, viewer_email
        FROM nicole_private.active_sessions s
        JOIN public.app_user u USING (user_id)
        WHERE s.token_hash = p_session_hash;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'Sesión inválida' USING ERRCODE = 'N3001';
        ELSIF viewer_email <> inv.email THEN
            RAISE EXCEPTION 'La invitación no corresponde a la cuenta activa' USING ERRCODE = 'N4002';
        END IF;
    END IF;

    IF inv.status <> 'PENDING' THEN
        RETURN 'NOOP';
    ELSIF inv.expires_at <= now_ts THEN
        UPDATE public.company_invitation
        SET status = 'EXPIRED', resolved_at = now_ts, updated_at = now_ts
        WHERE company_invitation.company_invitation_id = inv.company_invitation_id;
        PERFORM nicole_private.record_invitation_history(
            inv.company_id, inv.company_invitation_id, 'EXPIRED', NULL, NULL,
            inv.offered_profile_id, inv.token_hash, inv.expires_at
        );
        RETURN 'EXPIRED';
    END IF;

    UPDATE public.company_invitation
    SET status = 'REJECTED',
        resolved_at = now_ts,
        resolved_by_user_id = viewer_user,
        consent_evidence = jsonb_build_object('rejected_at', now_ts, 'authenticated', p_session_hash IS NOT NULL),
        updated_at = now_ts
    WHERE company_invitation.company_invitation_id = inv.company_invitation_id;

    PERFORM nicole_private.record_invitation_history(
        inv.company_id, inv.company_invitation_id, 'REJECTED',
        viewer_user, NULL, inv.offered_profile_id, inv.token_hash, inv.expires_at
    );
    RETURN 'REJECTED';
END;
$$;
REVOKE EXECUTE ON FUNCTION public.reject_company_invitation FROM PUBLIC;

-- =============================================================================
-- 5. Notificaciones internas de la cuenta (nicole_auth)
-- =============================================================================

CREATE OR REPLACE FUNCTION public.list_my_notifications(
    p_session_hash bytea, p_unread_only boolean DEFAULT false
) RETURNS TABLE (
    user_notification_id uuid, company_id uuid, notification_code varchar,
    payload jsonb, created_at timestamptz, read_at timestamptz
)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
    viewer_user uuid;
BEGIN
    SELECT s.user_id INTO viewer_user FROM nicole_private.active_sessions s
    WHERE s.token_hash = p_session_hash;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Sesión inválida' USING ERRCODE = 'N3001';
    END IF;
    RETURN QUERY
    SELECT n.user_notification_id, n.company_id, n.notification_code,
           n.payload, n.created_at, n.read_at
    FROM public.user_notification n
    WHERE n.user_id = viewer_user AND (NOT p_unread_only OR n.read_at IS NULL)
    ORDER BY n.created_at DESC, n.user_notification_id DESC;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.list_my_notifications FROM PUBLIC;

CREATE OR REPLACE FUNCTION public.mark_notification_read(
    p_session_hash bytea, p_notification_id uuid
) RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
    viewer_user uuid;
BEGIN
    SELECT s.user_id INTO viewer_user FROM nicole_private.active_sessions s
    WHERE s.token_hash = p_session_hash;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Sesión inválida' USING ERRCODE = 'N3001';
    END IF;
    UPDATE public.user_notification
    SET read_at = clock_timestamp()
    WHERE user_id = viewer_user AND user_notification_id = p_notification_id AND read_at IS NULL;
    RETURN FOUND;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.mark_notification_read FROM PUBLIC;
