-- El historial se escribe en la misma transacción que el cambio de negocio.
-- Las altas usan created_by y los cambios usan updated_by. El login SQL se conserva aparte.
CREATE OR REPLACE FUNCTION nicole_private.audit_assignment()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
    responsible text := CASE WHEN TG_OP = 'INSERT' THEN NEW.created_by ELSE NEW.updated_by END;
    operation text;
    tenant uuid;
BEGIN
    IF responsible IS NULL OR responsible !~ '[^[:space:]]' THEN
        responsible := session_user::text;
    END IF;
    IF TG_OP = 'INSERT' OR NEW.status IS DISTINCT FROM OLD.status THEN
        operation := CASE
            WHEN NEW.status = 'I' THEN 'REVOKE'
            WHEN TG_OP = 'INSERT' THEN 'ASSIGN'
            ELSE 'REACTIVATE'
        END;
    END IF;

    IF TG_TABLE_NAME = 'user_company' THEN
        IF operation IS NOT NULL THEN
            INSERT INTO public.user_company_audit (user_id, company_id, operation_code, reason, actor)
            VALUES (NEW.user_id, NEW.company_id, operation, NEW.access_reason, responsible);
        END IF;
        -- Estado y bloqueo son independientes. Una sentencia puede cambiar ambos.
        IF NEW.is_blocked <> coalesce(OLD.is_blocked, false) THEN
            INSERT INTO public.user_company_audit (user_id, company_id, operation_code, reason, actor)
            VALUES (NEW.user_id, NEW.company_id, CASE WHEN NEW.is_blocked THEN 'BLOCK' ELSE 'UNBLOCK' END,
                    NEW.access_reason, responsible);
        END IF;
    ELSIF operation IS NOT NULL AND TG_TABLE_NAME = 'user_profile' THEN
        INSERT INTO public.user_profile_audit (user_id, company_id, profile_id, operation_code, actor)
        VALUES (NEW.user_id, NEW.company_id, NEW.profile_id, operation, responsible);
    ELSIF operation IS NOT NULL AND TG_TABLE_NAME = 'profile_permission' THEN
        SELECT company_id INTO STRICT tenant FROM public.profile WHERE profile_id = NEW.profile_id;
        INSERT INTO public.profile_permission_audit (company_id, profile_id, permission_id, operation_code, actor)
        VALUES (tenant, NEW.profile_id, NEW.permission_id, operation, responsible);
    ELSIF operation IS NOT NULL AND TG_TABLE_NAME = 'profile_delegation' THEN
        INSERT INTO public.profile_delegation_audit (
            company_id, grantor_profile_id, target_profile_id, operation_code, actor
        ) VALUES (NEW.company_id, NEW.grantor_profile_id, NEW.target_profile_id, operation, responsible);
    END IF;
    RETURN NULL;
END;
$$;
REVOKE EXECUTE ON FUNCTION nicole_private.audit_assignment FROM PUBLIC;

CREATE OR REPLACE TRIGGER audit_user_company
AFTER INSERT OR UPDATE OF status, is_blocked ON public.user_company
FOR EACH ROW EXECUTE FUNCTION nicole_private.audit_assignment();

CREATE OR REPLACE TRIGGER audit_user_profile
AFTER INSERT OR UPDATE OF status ON public.user_profile
FOR EACH ROW EXECUTE FUNCTION nicole_private.audit_assignment();

CREATE OR REPLACE TRIGGER audit_profile_permission
AFTER INSERT OR UPDATE OF status ON public.profile_permission
FOR EACH ROW EXECUTE FUNCTION nicole_private.audit_assignment();

CREATE OR REPLACE TRIGGER audit_profile_delegation
AFTER INSERT OR UPDATE OF status ON public.profile_delegation
FOR EACH ROW EXECUTE FUNCTION nicole_private.audit_assignment();

-- Se registran los cambios de la cuenta, sin copiar correos, claves ni huellas.
-- Un fallo que inicia un bloqueo genera los dos eventos en la misma operación.
CREATE OR REPLACE FUNCTION nicole_private.audit_account()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
BEGIN
    INSERT INTO public.user_security_audit (user_id, operation_code, actor)
    SELECT NEW.user_id, event.code,
           CASE WHEN NEW.updated_by ~ '[^[:space:]]' THEN NEW.updated_by ELSE session_user::text END
    FROM (VALUES
        ('LOGIN_SUCCESS', NEW.last_login_at IS NOT NULL AND
            (OLD.last_login_at IS NULL OR NEW.last_login_at > OLD.last_login_at)),
        ('LOGIN_FAILED', NEW.failed_login_attempts > OLD.failed_login_attempts),
        ('TEMPORARY_LOCK', NEW.locked_until > statement_timestamp() AND
            NEW.locked_until IS DISTINCT FROM OLD.locked_until),
        ('BLOCK', NEW.is_blocked AND NOT OLD.is_blocked),
        ('UNBLOCK', NOT NEW.is_blocked AND OLD.is_blocked),
        ('PASSWORD_CHANGED', NEW.password_hash IS DISTINCT FROM OLD.password_hash),
        ('EMAIL_VERIFIED', NEW.email_verified_at IS NOT NULL AND
            NEW.email_verified_at IS DISTINCT FROM OLD.email_verified_at)
    ) AS event(code, changed)
    WHERE event.changed;
    RETURN NULL;
END;
$$;
REVOKE EXECUTE ON FUNCTION nicole_private.audit_account FROM PUBLIC;

CREATE OR REPLACE TRIGGER audit_account
AFTER UPDATE OF last_login_at, failed_login_attempts, locked_until, is_blocked, password_hash, email_verified_at
ON public.app_user FOR EACH ROW EXECUTE FUNCTION nicole_private.audit_account();

-- El servicio de autenticación no tiene una fila que actualizar para un correo desconocido.
CREATE OR REPLACE FUNCTION public.record_unknown_login_failure()
RETURNS void LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
    INSERT INTO public.user_security_audit (operation_code, actor) VALUES ('LOGIN_FAILED', session_user::text);
$$;
REVOKE EXECUTE ON FUNCTION public.record_unknown_login_failure FROM PUBLIC;

CREATE OR REPLACE FUNCTION nicole_private.audit_session_revocation()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
BEGIN
    IF NEW.revoked_at IS NOT NULL AND OLD.revoked_at IS NULL THEN
        INSERT INTO public.user_security_audit (user_id, company_id, profile_id, operation_code, actor)
        VALUES (NEW.user_id, NEW.company_id, NEW.profile_id, coalesce(NEW.revocation_code, 'SESSION_REVOKED'),
                coalesce(NEW.revoked_by::text, session_user::text));
    END IF;
    RETURN NULL;
END;
$$;
REVOKE EXECUTE ON FUNCTION nicole_private.audit_session_revocation FROM PUBLIC;

CREATE OR REPLACE TRIGGER audit_session_revocation
AFTER INSERT OR UPDATE OF revoked_at ON public.user_session
FOR EACH ROW EXECUTE FUNCTION nicole_private.audit_session_revocation();

CREATE OR REPLACE FUNCTION nicole_private.audit_password_reset()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        INSERT INTO public.user_security_audit (user_id, operation_code, actor)
        VALUES (NEW.user_id, 'PASSWORD_RESET_REQUESTED', session_user::text);
    END IF;
    IF NEW.used_at IS NOT NULL AND OLD.used_at IS NULL THEN
        INSERT INTO public.user_security_audit (user_id, operation_code, actor)
        VALUES (NEW.user_id, 'PASSWORD_RESET', session_user::text);
    END IF;
    RETURN NULL;
END;
$$;
REVOKE EXECUTE ON FUNCTION nicole_private.audit_password_reset FROM PUBLIC;

CREATE OR REPLACE TRIGGER audit_password_reset
AFTER INSERT OR UPDATE OF used_at ON public.account_token
FOR EACH ROW WHEN (NEW.purpose = 'PASSWORD_RESET')
EXECUTE FUNCTION nicole_private.audit_password_reset();

CREATE OR REPLACE FUNCTION nicole_private.audit_person_update()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
    prev jsonb := '{}'::jsonb;
    curr jsonb := '{}'::jsonb;
    responsible text := CASE WHEN NEW.updated_by ~ '[^[:space:]]' THEN NEW.updated_by ELSE session_user::text END;
BEGIN
    IF NEW.first_name IS DISTINCT FROM OLD.first_name THEN
        prev := prev || jsonb_build_object('first_name', OLD.first_name);
        curr := curr || jsonb_build_object('first_name', NEW.first_name);
    END IF;
    IF NEW.middle_name IS DISTINCT FROM OLD.middle_name THEN
        prev := prev || jsonb_build_object('middle_name', OLD.middle_name);
        curr := curr || jsonb_build_object('middle_name', NEW.middle_name);
    END IF;
    IF NEW.last_name IS DISTINCT FROM OLD.last_name THEN
        prev := prev || jsonb_build_object('last_name', OLD.last_name);
        curr := curr || jsonb_build_object('last_name', NEW.last_name);
    END IF;
    IF NEW.legal_name IS DISTINCT FROM OLD.legal_name THEN
        prev := prev || jsonb_build_object('legal_name', OLD.legal_name);
        curr := curr || jsonb_build_object('legal_name', NEW.legal_name);
    END IF;
    IF NEW.trade_name IS DISTINCT FROM OLD.trade_name THEN
        prev := prev || jsonb_build_object('trade_name', OLD.trade_name);
        curr := curr || jsonb_build_object('trade_name', NEW.trade_name);
    END IF;
    IF prev <> '{}'::jsonb THEN
        INSERT INTO public.person_audit (company_id, person_id, operation_code, actor, previous_values, new_values)
        VALUES (NEW.company_id, NEW.person_id, 'UPDATE', responsible, prev, curr);
    END IF;
    RETURN NULL;
END;
$$;
REVOKE EXECUTE ON FUNCTION nicole_private.audit_person_update FROM PUBLIC;

CREATE OR REPLACE TRIGGER audit_person_update
AFTER UPDATE OF first_name, middle_name, last_name, legal_name, trade_name ON public.person
FOR EACH ROW EXECUTE FUNCTION nicole_private.audit_person_update();

-- Por sentencia para cubrir también TRUNCATE y operaciones sin filas afectadas.
CREATE OR REPLACE FUNCTION nicole_private.protect_audit()
RETURNS trigger LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp
AS $$
BEGIN
    RAISE EXCEPTION 'El historial % solo admite nuevos eventos', TG_TABLE_NAME USING ERRCODE = 'N4003';
END;
$$;
REVOKE EXECUTE ON FUNCTION nicole_private.protect_audit FROM PUBLIC;

CREATE OR REPLACE TRIGGER protect_audit
BEFORE UPDATE OR DELETE OR TRUNCATE ON public.person_audit
FOR EACH STATEMENT EXECUTE FUNCTION nicole_private.protect_audit();

CREATE OR REPLACE TRIGGER protect_audit
BEFORE UPDATE OR DELETE OR TRUNCATE ON public.company_audit
FOR EACH STATEMENT EXECUTE FUNCTION nicole_private.protect_audit();

CREATE OR REPLACE TRIGGER protect_audit
BEFORE UPDATE OR DELETE OR TRUNCATE ON public.profile_delegation_audit
FOR EACH STATEMENT EXECUTE FUNCTION nicole_private.protect_audit();

CREATE OR REPLACE TRIGGER protect_audit
BEFORE UPDATE OR DELETE OR TRUNCATE ON public.company_invitation_history
FOR EACH STATEMENT EXECUTE FUNCTION nicole_private.protect_audit();

CREATE OR REPLACE TRIGGER protect_audit
BEFORE UPDATE OR DELETE OR TRUNCATE ON public.company_hierarchy_audit
FOR EACH STATEMENT EXECUTE FUNCTION nicole_private.protect_audit();

CREATE OR REPLACE TRIGGER protect_audit
BEFORE UPDATE OR DELETE OR TRUNCATE ON public.user_profile_audit
FOR EACH STATEMENT EXECUTE FUNCTION nicole_private.protect_audit();

CREATE OR REPLACE TRIGGER protect_audit
BEFORE UPDATE OR DELETE OR TRUNCATE ON public.profile_permission_audit
FOR EACH STATEMENT EXECUTE FUNCTION nicole_private.protect_audit();

CREATE OR REPLACE TRIGGER protect_audit
BEFORE UPDATE OR DELETE OR TRUNCATE ON public.user_company_audit
FOR EACH STATEMENT EXECUTE FUNCTION nicole_private.protect_audit();

CREATE OR REPLACE TRIGGER protect_audit
BEFORE UPDATE OR DELETE OR TRUNCATE ON public.user_security_audit
FOR EACH STATEMENT EXECUTE FUNCTION nicole_private.protect_audit();

CREATE OR REPLACE TRIGGER protect_audit
BEFORE UPDATE OR DELETE OR TRUNCATE ON public.company_approval
FOR EACH STATEMENT EXECUTE FUNCTION nicole_private.protect_audit();
