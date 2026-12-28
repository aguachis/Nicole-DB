-- La versión impide confirmar una contraseña que cambió durante la comparación del backend.
CREATE OR REPLACE FUNCTION nicole_private.refresh_credentials()
RETURNS trigger LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp
AS $$
BEGIN
    IF NEW.email IS DISTINCT FROM OLD.email THEN
        NEW.email_verified_at := NULL;
    END IF;
    IF NEW.password_hash IS DISTINCT FROM OLD.password_hash THEN
        NEW.password_changed_at := clock_timestamp();
        NEW.requires_new_password := false;
        NEW.failed_login_attempts := 0;
        NEW.locked_until := NULL;
    END IF;
    IF (NEW.password_hash, NEW.email, NEW.status, NEW.is_blocked, NEW.requires_new_password)
        IS DISTINCT FROM
       (OLD.password_hash, OLD.email, OLD.status, OLD.is_blocked, OLD.requires_new_password) THEN
        NEW.credential_version := gen_random_uuid();
    END IF;
    RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION nicole_private.refresh_credentials FROM PUBLIC;

CREATE OR REPLACE TRIGGER refresh_credentials
BEFORE UPDATE OF password_hash, email, status, is_blocked, requires_new_password ON public.app_user
FOR EACH ROW EXECUTE FUNCTION nicole_private.refresh_credentials();

-- Incluye cambios administrativos. Las sesiones anteriores tampoco reviven al desbloquear.
CREATE OR REPLACE FUNCTION nicole_private.invalidate_credentials()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
    changed_at timestamptz(3) := clock_timestamp();
BEGIN
    UPDATE public.account_token SET revoked_at = greatest(created_at, changed_at)
    WHERE user_id = NEW.user_id AND used_at IS NULL AND revoked_at IS NULL;

    UPDATE public.user_session SET revoked_at = greatest(created_at, changed_at),
        revocation_code = 'SESSION_REVOKED',
        revoked_by = CASE WHEN NEW.updated_by = NEW.user_id::text THEN NEW.user_id END
    WHERE user_id = NEW.user_id AND revoked_at IS NULL AND expires_at > changed_at;
    RETURN NULL;
END;
$$;
REVOKE EXECUTE ON FUNCTION nicole_private.invalidate_credentials FROM PUBLIC;

CREATE OR REPLACE TRIGGER invalidate_credentials
AFTER UPDATE ON public.app_user
FOR EACH ROW WHEN (NEW.credential_version IS DISTINCT FROM OLD.credential_version)
EXECUTE FUNCTION nicole_private.invalidate_credentials();

-- Quien llama mantiene bloqueada la cuenta. Los enlaces por correo sustituyen a los
-- anteriores del mismo tipo. Dos dispositivos pueden estar eligiendo perfil a la vez.
CREATE OR REPLACE FUNCTION nicole_private.issue_account_token(
    p_user_id uuid, p_purpose text, p_hash bytea
) RETURNS void LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
    issued timestamptz(3) := clock_timestamp();
    lifetime interval := CASE p_purpose
        WHEN 'SELECT_PROFILE' THEN interval '5 minutes'
        WHEN 'PASSWORD_CHANGE' THEN interval '5 minutes'
        WHEN 'PASSWORD_RESET' THEN interval '15 minutes'
        WHEN 'EMAIL_VERIFICATION' THEN interval '24 hours'
    END;
BEGIN
    IF lifetime IS NULL OR octet_length(p_hash) IS DISTINCT FROM 32 THEN
        RAISE EXCEPTION 'Finalidad o huella inválida' USING ERRCODE = 'N1001';
    END IF;
    IF p_purpose IN ('PASSWORD_RESET', 'EMAIL_VERIFICATION') THEN
        UPDATE public.account_token SET revoked_at = greatest(created_at, issued)
        WHERE user_id = p_user_id AND purpose = p_purpose AND used_at IS NULL AND revoked_at IS NULL;
    END IF;
    INSERT INTO public.account_token (user_id, purpose, token_hash, created_at, expires_at)
    VALUES (p_user_id, p_purpose, p_hash, issued, issued + lifetime);
END;
$$;
REVOKE EXECUTE ON FUNCTION nicole_private.issue_account_token FROM PUBLIC;

-- Orden de bloqueo común para solicitudes y consumos concurrentes. Después de esperar por
-- la cuenta se vuelve a consultar la huella y la hora, incluso dentro de una transacción larga.
CREATE OR REPLACE FUNCTION nicole_private.lock_token_account(p_hash bytea, p_purpose text)
RETURNS uuid LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
    account_id uuid;
BEGIN
    SELECT u.user_id INTO account_id
    FROM public.account_token t JOIN public.app_user u ON u.user_id = t.user_id
    WHERE t.token_hash = p_hash AND t.purpose = p_purpose AND t.used_at IS NULL AND t.revoked_at IS NULL
      AND u.status = 'A' AND NOT u.is_blocked
    FOR NO KEY UPDATE OF u;
    IF NOT FOUND THEN RETURN NULL; END IF;
    PERFORM FROM public.account_token t
    WHERE t.user_id = account_id AND t.token_hash = p_hash AND t.purpose = p_purpose
      AND t.used_at IS NULL AND t.revoked_at IS NULL AND t.created_at <= clock_timestamp()::timestamptz(3)
      AND t.expires_at > clock_timestamp()::timestamptz(3)
    FOR UPDATE;
    IF NOT FOUND THEN RETURN NULL; END IF;
    RETURN account_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION nicole_private.lock_token_account FROM PUBLIC;

CREATE OR REPLACE FUNCTION nicole_private.consume_account_token(p_hash bytea, p_purpose text)
RETURNS boolean LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
    consumed timestamptz(3) := clock_timestamp();
BEGIN
    UPDATE public.account_token SET used_at = consumed
    WHERE token_hash = p_hash AND purpose = p_purpose AND used_at IS NULL AND revoked_at IS NULL
      AND created_at <= consumed AND expires_at > consumed;
    RETURN FOUND;
END;
$$;
REVOKE EXECUTE ON FUNCTION nicole_private.consume_account_token FROM PUBLIC;

-- Solo el backend conoce el destinatario. El cliente recibe la misma respuesta en todos los casos.
CREATE OR REPLACE FUNCTION nicole_private.request_account_link(p_email text, p_hash bytea, p_purpose text)
RETURNS text LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
    account_id uuid;
    destination text;
BEGIN
    SELECT u.user_id, u.email INTO account_id, destination FROM public.app_user u
    WHERE u.email = lower(btrim(p_email)) AND u.status = 'A' AND NOT u.is_blocked
      AND (p_purpose = 'PASSWORD_RESET' OR (p_purpose = 'EMAIL_VERIFICATION' AND u.email_verified_at IS NULL))
    FOR NO KEY UPDATE;
    IF NOT FOUND THEN RETURN NULL; END IF;
    PERFORM nicole_private.issue_account_token(account_id, p_purpose, p_hash);
    RETURN destination;
END;
$$;
REVOKE EXECUTE ON FUNCTION nicole_private.request_account_link FROM PUBLIC;

CREATE OR REPLACE FUNCTION public.request_email_verification(p_email text, p_token_hash bytea)
RETURNS text LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
    SELECT nicole_private.request_account_link(p_email, p_token_hash, 'EMAIL_VERIFICATION');
$$;
REVOKE EXECUTE ON FUNCTION public.request_email_verification FROM PUBLIC;

CREATE OR REPLACE FUNCTION public.verify_email(p_token_hash bytea)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
    account_id uuid := nicole_private.lock_token_account(p_token_hash, 'EMAIL_VERIFICATION');
BEGIN
    IF account_id IS NULL OR NOT nicole_private.consume_account_token(p_token_hash, 'EMAIL_VERIFICATION') THEN
        RETURN false;
    END IF;
    UPDATE public.app_user SET email_verified_at = clock_timestamp(),
        updated_by = account_id::text, updated_at = clock_timestamp()
    WHERE user_id = account_id AND email_verified_at IS NULL;
    RETURN FOUND;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.verify_email FROM PUBLIC;

CREATE OR REPLACE FUNCTION public.request_password_reset(p_email text, p_token_hash bytea)
RETURNS text LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
    SELECT nicole_private.request_account_link(p_email, p_token_hash, 'PASSWORD_RESET');
$$;
REVOKE EXECUTE ON FUNCTION public.request_password_reset FROM PUBLIC;

-- Un enlace de recuperación permite salir de un bloqueo temporal, nunca del administrativo.
-- El cambio voluntario exige una comprobación reciente de la contraseña actual.
CREATE OR REPLACE FUNCTION nicole_private.replace_password(p_hash bytea, p_purpose text, p_new_password_hash text)
RETURNS boolean LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
    account_id uuid;
BEGIN
    IF p_new_password_hash IS NULL OR p_new_password_hash !~ '[^[:space:]]'
       OR length(p_new_password_hash) > 500 THEN
        RAISE EXCEPTION 'Huella de contraseña inválida' USING ERRCODE = 'N1001';
    END IF;
    account_id := nicole_private.lock_token_account(p_hash, p_purpose);
    IF account_id IS NULL OR NOT EXISTS (
        SELECT FROM public.app_user WHERE user_id = account_id AND password_hash <> p_new_password_hash
          AND (p_purpose = 'PASSWORD_RESET' OR locked_until IS NULL OR locked_until <= clock_timestamp())
    ) THEN RETURN false; END IF;

    IF NOT nicole_private.consume_account_token(p_hash, p_purpose) THEN RETURN false; END IF;
    UPDATE public.app_user SET password_hash = p_new_password_hash, updated_by = account_id::text,
        updated_at = clock_timestamp() WHERE user_id = account_id;
    RETURN true;
END;
$$;
REVOKE EXECUTE ON FUNCTION nicole_private.replace_password FROM PUBLIC;

CREATE OR REPLACE FUNCTION public.reset_password(p_token_hash bytea, p_new_password_hash text)
RETURNS boolean LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
    SELECT nicole_private.replace_password(p_token_hash, 'PASSWORD_RESET', p_new_password_hash);
$$;
REVOKE EXECUTE ON FUNCTION public.reset_password FROM PUBLIC;

CREATE OR REPLACE FUNCTION public.change_password(p_token_hash bytea, p_new_password_hash text)
RETURNS boolean LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
    SELECT nicole_private.replace_password(p_token_hash, 'PASSWORD_CHANGE', p_new_password_hash);
$$;
REVOKE EXECUTE ON FUNCTION public.change_password FROM PUBLIC;
