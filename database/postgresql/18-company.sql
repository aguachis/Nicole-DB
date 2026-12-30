-- Proyección compartida por consulta, edición y auditoría. La jerarquía se consulta por separado.
CREATE OR REPLACE FUNCTION nicole_private.company_fields(c public.company)
RETURNS jsonb LANGUAGE sql STABLE SET search_path = pg_catalog, pg_temp
AS $$
    SELECT jsonb_build_object(
        'business_name', c.business_name, 'trade_name', c.trade_name,
        'main_address', c.main_address, 'email', c.email, 'timezone', c.timezone,
        'taxpayer_type_id', c.taxpayer_type_id, 'tax_regime_id', c.tax_regime_id,
        'is_accounting_required', c.is_accounting_required,
        'is_special_taxpayer', c.is_special_taxpayer, 'special_taxpayer_resolution', c.special_taxpayer_resolution,
        'is_withholding_agent', c.is_withholding_agent, 'withholding_agent_resolution', c.withholding_agent_resolution,
        'is_qualified_artisan', c.is_qualified_artisan, 'artisan_qualification', c.artisan_qualification,
        'representative_id', c.representative_id
    );
$$;
REVOKE EXECUTE ON FUNCTION nicole_private.company_fields FROM PUBLIC;

CREATE OR REPLACE FUNCTION nicole_private.audit_company_update()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
BEGIN
    INSERT INTO public.company_audit (company_id, actor, previous_values, new_values)
    SELECT NEW.company_id, CASE WHEN NEW.updated_by ~ '[^[:space:]]' THEN NEW.updated_by ELSE session_user::text END,
           jsonb_object_agg(prior.key, prior.value), jsonb_object_agg(curr.key, curr.value)
    FROM jsonb_each(nicole_private.company_fields(OLD)) prior
    JOIN jsonb_each(nicole_private.company_fields(NEW)) curr USING (key)
    WHERE prior.value IS DISTINCT FROM curr.value
    HAVING count(*) > 0;
    RETURN NULL;
END;
$$;
REVOKE EXECUTE ON FUNCTION nicole_private.audit_company_update FROM PUBLIC;

CREATE OR REPLACE TRIGGER audit_company_update
AFTER UPDATE ON public.company
FOR EACH ROW WHEN (OLD.setup_completed_at IS NOT NULL)
EXECUTE FUNCTION nicole_private.audit_company_update();

CREATE OR REPLACE FUNCTION public.get_company(p_user_id uuid, p_company_id uuid, p_profile_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
    result jsonb;
BEGIN
    PERFORM nicole_private.require_permission(p_user_id, p_company_id, p_profile_id, 'company.read');
    SELECT nicole_private.company_fields(c) || jsonb_build_object(
        'company_id', c.company_id, 'identification', c.identification, 'status', c.status,
        'currency', c.currency, 'language_code', c.language_code, 'environment', c.environment,
        'taxpayer_type_name', t.name, 'tax_regime_code', r.code, 'tax_regime_name', r.name,
        'representative_name', p.legal_name, 'representative_type_code', doc.code,
        'representative_identification', doc.identification,
        'setup_completed_at', c.setup_completed_at, 'setup_completed_by', c.setup_completed_by,
        'created_at', c.created_at, 'updated_at', c.updated_at
    ) INTO STRICT result
    FROM public.company c
    JOIN public.taxpayer_type t USING (taxpayer_type_id)
    JOIN public.tax_regime r USING (tax_regime_id)
    JOIN public.person p ON (p.company_id, p.person_id) = (c.company_id, c.representative_id)
    LEFT JOIN LATERAL (
        SELECT it.code, i.identification
        FROM public.person_identification i JOIN public.identification_type it USING (identification_type_id)
        WHERE (i.company_id, i.person_id) = (p.company_id, p.person_id)
          AND it.allows_natural_person AND it.code <> 'CONSUMIDOR_FINAL' AND it.status = 'A'
        ORDER BY i.is_primary DESC, i.person_identification_id LIMIT 1
    ) doc ON true
    WHERE c.company_id = p_company_id AND c.setup_completed_at IS NOT NULL;
    RETURN result;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.get_company FROM PUBLIC;

CREATE OR REPLACE FUNCTION public.update_company(
    p_user_id uuid, p_company_id uuid, p_profile_id uuid, p_changes jsonb
) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
    original public.company;
    edited public.company;
    fields jsonb;
    regime_code text;
BEGIN
    PERFORM nicole_private.require_permission(p_user_id, p_company_id, p_profile_id, 'company.update');
    SELECT * INTO original FROM public.company
    WHERE company_id = p_company_id AND setup_completed_at IS NOT NULL FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Se requiere una empresa configurada' USING ERRCODE = 'N3001';
    END IF;
    IF jsonb_typeof(p_changes) IS DISTINCT FROM 'object' THEN
        RAISE EXCEPTION 'Se requiere un objeto de cambios' USING ERRCODE = 'N1001';
    END IF;
    -- Como en la configuración inicial, el régimen se selecciona por código.
    fields := nicole_private.company_fields(original) - 'tax_regime_id';
    IF EXISTS (
        SELECT FROM jsonb_each(p_changes) j
        WHERE (NOT fields ? j.key AND j.key <> 'tax_regime_code')
           OR CASE WHEN j.value = 'null'::jsonb THEN j.key NOT IN
                  ('trade_name','special_taxpayer_resolution','withholding_agent_resolution','artisan_qualification')
              WHEN starts_with(j.key, 'is_') THEN jsonb_typeof(j.value) <> 'boolean'
              ELSE jsonb_typeof(j.value) <> 'string' OR (p_changes->>j.key) !~ '[^[:space:]]' END
    ) THEN
        RAISE EXCEPTION 'Campo de empresa desconocido o inválido' USING ERRCODE = 'N1001';
    END IF;
    edited := jsonb_populate_record(original, p_changes - 'tax_regime_code');
    IF p_changes ?| ARRAY['taxpayer_type_id','tax_regime_code'] THEN
        SELECT code INTO STRICT regime_code FROM public.tax_regime WHERE tax_regime_id = original.tax_regime_id;
        edited.tax_regime_id := nicole_private.check_setup_catalogs(
            jsonb_build_object('taxpayer_type_id', original.taxpayer_type_id, 'tax_regime_code', regime_code)
            || p_changes);
    END IF;
    -- Marcar una condición como negativa elimina su resolución anterior.
    IF NOT edited.is_special_taxpayer THEN edited.special_taxpayer_resolution := NULL; END IF;
    IF NOT edited.is_withholding_agent THEN edited.withholding_agent_resolution := NULL; END IF;
    IF NOT edited.is_qualified_artisan THEN edited.artisan_qualification := NULL; END IF;

    IF edited IS NOT DISTINCT FROM original THEN RETURN 'NOOP'; END IF;
    IF edited.representative_id IS DISTINCT FROM original.representative_id THEN
        PERFORM FROM public.person p
        JOIN public.person_identification i USING (company_id, person_id)
        JOIN public.identification_type it USING (identification_type_id)
        WHERE p.company_id = p_company_id AND p.person_id = edited.representative_id
          AND p.status = 'A' AND p.person_type = 'N' AND p.first_name IS NOT NULL AND p.last_name IS NOT NULL
          AND it.status = 'A' AND it.allows_natural_person AND it.code <> 'CONSUMIDOR_FINAL'
        FOR SHARE;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'Se requiere una persona natural activa e identificada de la empresa' USING ERRCODE = 'N4003';
        END IF;
    END IF;

    UPDATE public.company SET
        business_name = edited.business_name, trade_name = edited.trade_name, main_address = edited.main_address,
        email = edited.email, timezone = edited.timezone, representative_id = edited.representative_id,
        taxpayer_type_id = edited.taxpayer_type_id, tax_regime_id = edited.tax_regime_id,
        is_accounting_required = edited.is_accounting_required, is_special_taxpayer = edited.is_special_taxpayer,
        special_taxpayer_resolution = edited.special_taxpayer_resolution,
        is_withholding_agent = edited.is_withholding_agent, withholding_agent_resolution = edited.withholding_agent_resolution,
        is_qualified_artisan = edited.is_qualified_artisan, artisan_qualification = edited.artisan_qualification,
        updated_by = p_user_id::text, updated_at = statement_timestamp()
    WHERE company_id = p_company_id;
    RETURN 'UPDATE';
EXCEPTION WHEN invalid_text_representation THEN
    RAISE EXCEPTION 'Identificador de representante inválido' USING ERRCODE = 'N1001';
END;
$$;
REVOKE EXECUTE ON FUNCTION public.update_company FROM PUBLIC;
