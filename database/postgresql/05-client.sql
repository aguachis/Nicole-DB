-- Las FK comprueban la titularidad. Este trigger comprueba además la vigencia y el uso facturable.
CREATE OR REPLACE FUNCTION nicole_private.check_client_billing()
RETURNS trigger LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp
AS $$
BEGIN
    -- Un cambio de contacto conserva la identificación histórica. Reactivar sí exige validarla.
    IF TG_OP = 'UPDATE' AND (NEW.status = OLD.status OR NEW.status = 'I')
       AND (NEW.company_id, NEW.person_id, NEW.default_billing_identification_id)
           IS NOT DISTINCT FROM (OLD.company_id, OLD.person_id, OLD.default_billing_identification_id) THEN
        RETURN NEW;
    END IF;
    PERFORM FROM public.person_identification i
    JOIN public.person p USING (company_id, person_id)
    JOIN public.identification_type t USING (identification_type_id)
    WHERE i.company_id = NEW.company_id AND i.person_identification_id = NEW.default_billing_identification_id
      AND p.person_id = NEW.person_id AND p.status = 'A'
      AND t.status = 'A' AND t.is_billing_allowed
    FOR SHARE OF i, p, t;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'La identificación debe pertenecer a la persona activa y admitir facturación'
            USING ERRCODE = 'N4003';
    END IF;
    RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION nicole_private.check_client_billing FROM PUBLIC;

CREATE OR REPLACE TRIGGER check_client_billing
BEFORE INSERT OR UPDATE OF company_id, default_billing_identification_id, person_id, status
ON public.client FOR EACH ROW EXECUTE FUNCTION nicole_private.check_client_billing();

CREATE OR REPLACE FUNCTION public.create_client(
    p_user_id uuid, p_company_id uuid, p_profile_id uuid,
    p_billing_address text, p_phone text, p_email text,
    p_person_id uuid DEFAULT NULL, p_default_billing_identification_id bigint DEFAULT NULL,
    p_type_code text DEFAULT NULL, p_identification text DEFAULT NULL, p_person_type text DEFAULT NULL,
    p_first_name text DEFAULT NULL, p_middle_name text DEFAULT NULL, p_last_name text DEFAULT NULL,
    p_legal_name text DEFAULT NULL, p_trade_name text DEFAULT NULL,
    p_credit_limit numeric DEFAULT NULL, p_payment_term_days integer DEFAULT NULL,
    p_accounts_receivable text DEFAULT NULL, p_remarks text DEFAULT NULL
) RETURNS TABLE (client_id uuid, person_id uuid, default_billing_identification_id bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
BEGIN
    PERFORM nicole_private.require_permission(p_user_id, p_company_id, p_profile_id, 'client.create');
    IF p_person_id IS NULL THEN
        IF p_default_billing_identification_id IS NOT NULL THEN
            RAISE EXCEPTION 'La identificación facturable explícita requiere person_id' USING ERRCODE = 'N1001';
        END IF;
        SELECT r.person_id, r.person_identification_id INTO person_id, default_billing_identification_id
        FROM nicole_private.resolve_or_create_person(
            p_company_id, p_type_code, p_identification, p_person_type, p_user_id::text, p_user_id,
            p_first_name, p_middle_name, p_last_name, p_legal_name, p_trade_name
        ) r;
    ELSE
        IF p_default_billing_identification_id IS NULL OR num_nonnulls(
            p_type_code, p_identification, p_person_type, p_first_name, p_middle_name,
            p_last_name, p_legal_name, p_trade_name
        ) > 0 THEN
            RAISE EXCEPTION 'Indique solo la persona existente y su identificación facturable'
                USING ERRCODE = 'N1001';
        END IF;
        person_id := p_person_id;
        default_billing_identification_id := p_default_billing_identification_id;
    END IF;

    INSERT INTO public.client AS c (
        company_id, person_id, default_billing_identification_id, billing_address, phone, email,
        credit_limit, payment_term_days, accounts_receivable, remarks, created_by
    ) VALUES (
        p_company_id, person_id, default_billing_identification_id, btrim(p_billing_address),
        btrim(p_phone), btrim(p_email), p_credit_limit, p_payment_term_days,
        nullif(btrim(p_accounts_receivable), ''), nullif(btrim(p_remarks), ''), p_user_id::text
    )
    ON CONFLICT ON CONSTRAINT uq_client_company_person DO NOTHING
    RETURNING c.client_id INTO client_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Ya existe una relación con esta empresa. Si está inactiva debe reactivarse'
            USING ERRCODE = 'N4001';
    END IF;
    RETURN NEXT;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.create_client FROM PUBLIC;

-- PATCH. Un campo omitido conserva su valor. Un null explícito limpia un dato opcional.
CREATE OR REPLACE FUNCTION public.update_client(
    p_user_id uuid, p_company_id uuid, p_profile_id uuid, p_client_id uuid, p_changes jsonb
) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
    current_client public.client%ROWTYPE;
    edited public.client%ROWTYPE;
BEGIN
    PERFORM nicole_private.require_permission(p_user_id, p_company_id, p_profile_id, 'client.update');
    IF jsonb_typeof(p_changes) IS DISTINCT FROM 'object' THEN
        RAISE EXCEPTION 'Se requiere un objeto de cambios' USING ERRCODE = 'N1001';
    END IF;
    IF (p_changes - ARRAY['billing_address','phone','email','credit_limit','payment_term_days',
                          'default_billing_identification_id','accounts_receivable','remarks']) <> '{}'::jsonb
       OR EXISTS (
           SELECT FROM jsonb_each(p_changes) j
           WHERE jsonb_typeof(j.value) NOT IN ('null', CASE WHEN j.key IN (
               'credit_limit', 'payment_term_days', 'default_billing_identification_id'
           ) THEN 'number' ELSE 'string' END)
       ) THEN
        RAISE EXCEPTION 'Campo o tipo de dato no permitido' USING ERRCODE = 'N1001';
    END IF;
    SELECT * INTO current_client FROM public.client
    WHERE client_id = p_client_id AND company_id = p_company_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Cliente no encontrado en esta empresa' USING ERRCODE = 'N2001';
    END IF;
    edited := jsonb_populate_record(current_client, p_changes);
    IF p_changes ? 'billing_address' THEN edited.billing_address := btrim(edited.billing_address); END IF;
    IF p_changes ? 'phone' THEN edited.phone := btrim(edited.phone); END IF;
    IF p_changes ? 'email' THEN edited.email := btrim(edited.email); END IF;
    IF p_changes ? 'accounts_receivable' THEN
        edited.accounts_receivable := nullif(btrim(edited.accounts_receivable), '');
    END IF;
    IF p_changes ? 'remarks' THEN edited.remarks := nullif(btrim(edited.remarks), ''); END IF;

    IF edited IS NOT DISTINCT FROM current_client THEN
        RETURN 'NOOP';
    END IF;
    UPDATE public.client
    SET billing_address = edited.billing_address, phone = edited.phone, email = edited.email,
        credit_limit = edited.credit_limit, payment_term_days = edited.payment_term_days,
        default_billing_identification_id = edited.default_billing_identification_id,
        accounts_receivable = edited.accounts_receivable, remarks = edited.remarks,
        updated_by = p_user_id::text, updated_at = statement_timestamp()
    WHERE client_id = p_client_id AND company_id = p_company_id;
    RETURN 'UPDATE';
END;
$$;
REVOKE EXECUTE ON FUNCTION public.update_client FROM PUBLIC;

CREATE OR REPLACE FUNCTION nicole_private.set_client_active(
    p_user_id uuid, p_company_id uuid, p_profile_id uuid, p_client_id uuid, p_active boolean
) RETURNS text
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
    action text := CASE WHEN p_active THEN 'reactivate' ELSE 'deactivate' END;
    desired char(1) := CASE WHEN p_active THEN 'A' ELSE 'I' END;
    previous char(1);
BEGIN
    PERFORM nicole_private.require_permission(p_user_id, p_company_id, p_profile_id, 'client.' || action);
    SELECT status INTO previous FROM public.client
    WHERE company_id = p_company_id AND client_id = p_client_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Cliente no encontrado en esta empresa' USING ERRCODE = 'N2001';
    ELSIF previous = desired THEN
        RETURN 'NOOP';
    END IF;
    UPDATE public.client
    SET status = desired, updated_by = p_user_id::text, updated_at = statement_timestamp()
    WHERE company_id = p_company_id AND client_id = p_client_id;
    RETURN upper(action);
END;
$$;
REVOKE EXECUTE ON FUNCTION nicole_private.set_client_active FROM PUBLIC;

CREATE OR REPLACE FUNCTION public.deactivate_client(
    p_user_id uuid, p_company_id uuid, p_profile_id uuid, p_client_id uuid
) RETURNS text LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
    SELECT nicole_private.set_client_active(p_user_id, p_company_id, p_profile_id, p_client_id, false);
$$;
REVOKE EXECUTE ON FUNCTION public.deactivate_client FROM PUBLIC;

CREATE OR REPLACE FUNCTION public.reactivate_client(
    p_user_id uuid, p_company_id uuid, p_profile_id uuid, p_client_id uuid
) RETURNS text LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
    SELECT nicole_private.set_client_active(p_user_id, p_company_id, p_profile_id, p_client_id, true);
$$;
REVOKE EXECUTE ON FUNCTION public.reactivate_client FROM PUBLIC;
