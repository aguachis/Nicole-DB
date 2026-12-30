-- Un formulario por empresa. Las únicas claves editables son las que figuran en form.
-- El RUC, la moneda, el idioma y la condición de matriz siempre proceden de las tablas.
CREATE OR REPLACE VIEW nicole_private.company_setup_form AS
SELECT c.company_id, c.identification, c.currency, c.language_code,
       b.company_branch_id, ep.company_emission_point_id,
       jsonb_build_object(
           'business_name', c.business_name, 'trade_name', c.trade_name,
           'main_address', c.main_address, 'email', c.email, 'timezone', c.timezone,
           'taxpayer_type_id', c.taxpayer_type_id, 'tax_regime_code', r.code,
           'is_accounting_required', c.is_accounting_required,
           'is_special_taxpayer', c.is_special_taxpayer,
           'special_taxpayer_resolution', c.special_taxpayer_resolution,
           'is_withholding_agent', c.is_withholding_agent,
           'withholding_agent_resolution', c.withholding_agent_resolution,
           'is_qualified_artisan', c.is_qualified_artisan, 'artisan_qualification', c.artisan_qualification,
           'branch_name', b.branch_name, 'branch_phone', b.phone, 'branch_email', b.email,
           'province_code', ca.province_code, 'canton_code', ca.canton_code,
           'establishment_code', b.establishment_code, 'emission_point_code', ep.emission_point_code,
           'emission_point_name', ep.name
       ) || coalesce(c.setup_draft, jsonb_build_object(
           'replace_representative', false, 'representative_type_code', t.code,
           'representative_identification', i.identification, 'representative_first_name', p.first_name,
           'representative_middle_name', p.middle_name, 'representative_last_name', p.last_name
       )) AS form
FROM public.company c
JOIN public.company_branch b ON b.company_id = c.company_id AND b.is_main AND b.status = 'A'
JOIN public.company_emission_point ep ON ep.company_branch_id = b.company_branch_id AND ep.status = 'A'
JOIN public.person p ON (p.company_id, p.person_id) = (c.company_id, c.representative_id)
LEFT JOIN public.person_identification i ON (i.company_id, i.person_id) = (p.company_id, p.person_id) AND i.is_primary
LEFT JOIN public.identification_type t USING (identification_type_id)
LEFT JOIN public.tax_regime r USING (tax_regime_id)
LEFT JOIN public.canton ca ON ca.canton_code = b.canton_code
WHERE c.setup_completed_at IS NULL;

CREATE OR REPLACE FUNCTION public.get_company_setup(p_user_id uuid, p_company_id uuid, p_profile_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
    result jsonb;
BEGIN
    PERFORM nicole_private.require_permission(p_user_id, p_company_id, p_profile_id, 'company.setup');
    SELECT jsonb_build_object(
        'identification', f.identification, 'currency', f.currency, 'language_code', f.language_code,
        'form', f.form,
        'tax_options', (SELECT coalesce(jsonb_agg(jsonb_build_object(
            'taxpayer_type_id', t.taxpayer_type_id, 'taxpayer_type_name', t.name,
            'tax_regime_code', r.code, 'tax_regime_name', r.name
        ) ORDER BY t.taxpayer_type_id, r.code), '[]')
        FROM public.taxpayer_type_regime tr
        JOIN public.taxpayer_type t USING (taxpayer_type_id)
        JOIN public.tax_regime r USING (tax_regime_id)
        WHERE tr.status = 'A' AND t.status = 'A' AND r.status = 'A'),
        'locations', (SELECT coalesce(jsonb_agg(jsonb_build_object(
            'province_code', pr.province_code, 'province_name', pr.name,
            'canton_code', ca.canton_code, 'canton_name', ca.name
        ) ORDER BY pr.name, ca.name), '[]')
        FROM public.canton ca JOIN public.province pr USING (province_code)
        WHERE ca.status = 'A' AND pr.status = 'A'),
        'identification_types', (SELECT coalesce(jsonb_agg(jsonb_build_object(
            'code', t.code, 'name', t.name
        ) ORDER BY t.name), '[]') FROM public.identification_type t
        WHERE t.status = 'A' AND t.allows_natural_person AND t.code <> 'CONSUMIDOR_FINAL')
    ) INTO STRICT result FROM nicole_private.company_setup_form f WHERE f.company_id = p_company_id;
    RETURN result;
EXCEPTION WHEN no_data_found OR too_many_rows THEN
    RAISE EXCEPTION 'Se requiere la matriz con un único punto inicial activo' USING ERRCODE = 'N4003';
END;
$$;
REVOKE EXECUTE ON FUNCTION public.get_company_setup FROM PUBLIC;

-- Al guardar y al finalizar se vuelven a validar todas las selecciones, incluso las del borrador anterior.
CREATE OR REPLACE FUNCTION nicole_private.check_setup_catalogs(f jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
    regime_id uuid;
    taxpayer text := f->>'taxpayer_type_id';
    province text := f->>'province_code';
    canton text := f->>'canton_code';
BEGIN
    IF taxpayer IS NOT NULL THEN
        PERFORM FROM public.taxpayer_type t WHERE t.taxpayer_type_id::text = taxpayer AND t.status = 'A' FOR SHARE;
        IF NOT FOUND THEN RAISE EXCEPTION 'Tipo tributario no disponible' USING ERRCODE = 'N2002'; END IF;
    END IF;
    IF f->>'tax_regime_code' IS NOT NULL THEN
        SELECT r.tax_regime_id INTO regime_id FROM public.tax_regime r
        WHERE r.code = f->>'tax_regime_code' AND r.status = 'A' FOR SHARE;
        IF NOT FOUND THEN RAISE EXCEPTION 'Régimen no disponible' USING ERRCODE = 'N2002'; END IF;
    END IF;
    IF taxpayer IS NOT NULL AND regime_id IS NOT NULL THEN
        PERFORM FROM public.taxpayer_type_regime tr
        WHERE tr.taxpayer_type_id = taxpayer AND tr.tax_regime_id = regime_id AND tr.status = 'A' FOR SHARE;
        IF NOT FOUND THEN RAISE EXCEPTION 'Régimen incompatible con el tipo' USING ERRCODE = 'N4003'; END IF;
    END IF;

    IF canton IS NOT NULL THEN
        PERFORM FROM public.canton ca JOIN public.province pr USING (province_code)
        WHERE ca.canton_code = canton AND pr.province_code = province
          AND ca.status = 'A' AND pr.status = 'A' FOR SHARE;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'Se requiere un cantón activo de la provincia seleccionada' USING ERRCODE = 'N4003';
        END IF;
    ELSIF province IS NOT NULL THEN
        PERFORM FROM public.province pr WHERE pr.province_code = province AND pr.status = 'A' FOR SHARE;
        IF NOT FOUND THEN RAISE EXCEPTION 'Provincia no disponible' USING ERRCODE = 'N2002'; END IF;
    END IF;
    RETURN regime_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION nicole_private.check_setup_catalogs FROM PUBLIC;

-- Al guardar solo se valida la propuesta. No se crean personas ni documentos con un borrador.
CREATE OR REPLACE FUNCTION nicole_private.setup_representative(
    p_user_id uuid, p_company_id uuid, p_initial_id uuid, f jsonb, p_finish boolean,
    p_accredited_type_code text, p_accredited_identification text
) RETURNS uuid LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
    replacing boolean := (f->>'replace_representative')::boolean;
    type_code text := f->>'representative_type_code';
    document text := f->>'representative_identification';
    given_name text := f->>'representative_first_name';
    middle text := f->>'representative_middle_name';
    surname text := f->>'representative_last_name';
    doc record;
    target_id uuid := p_initial_id;
    needs_document boolean;
BEGIN
    IF replacing IS NULL OR length(given_name) > 200 OR length(middle) > 80 OR length(surname) > 80
       OR length(concat_ws(' ', given_name, middle, surname)) > 250
       OR length(document) > 20 OR upper(translate(document, ' -.', '')) !~ '^[A-Z0-9]+$' THEN
        RAISE EXCEPTION 'Datos inválidos del representante' USING ERRCODE = 'N1001';
    END IF;
    IF type_code IS NOT NULL THEN
        PERFORM FROM public.identification_type t WHERE t.code = type_code AND t.status = 'A'
            AND t.allows_natural_person AND t.code <> 'CONSUMIDOR_FINAL' FOR SHARE;
        IF NOT FOUND THEN RAISE EXCEPTION 'Tipo de documento no disponible' USING ERRCODE = 'N1002'; END IF;
        IF document IS NOT NULL THEN
            SELECT * INTO STRICT doc FROM public.validate_identification(type_code, document, 'N');
        END IF;
    END IF;
    IF NOT p_finish THEN RETURN p_initial_id; END IF;
    IF type_code IS NULL OR document IS NULL OR given_name IS NULL OR surname IS NULL THEN
        RAISE EXCEPTION 'Complete el documento, nombre y apellidos del representante' USING ERRCODE = 'N1001';
    END IF;

    PERFORM nicole_private.lock_document(p_company_id, type_code, doc.normalized_identification);
    SELECT NOT EXISTS (SELECT FROM public.person_identification i
        WHERE i.company_id = p_company_id AND i.person_id = p_initial_id) INTO needs_document;
    -- El servicio aporta la identidad acreditada para esta empresa fuera del JSON editable.
    IF (replacing OR needs_document) AND
       (p_accredited_type_code IS DISTINCT FROM type_code OR
        upper(translate(p_accredited_identification, ' -.', '')) IS DISTINCT FROM doc.normalized_identification) THEN
        RAISE EXCEPTION 'Falta acreditar identidad y representación' USING ERRCODE = 'N4002';
    END IF;

    IF replacing THEN
        SELECT r.person_id INTO STRICT target_id FROM nicole_private.resolve_or_create_person(
            p_company_id, type_code, document, 'N', p_user_id::text, p_user_id, given_name, middle, surname
        ) r;
    ELSIF needs_document THEN
        INSERT INTO public.person_identification (
            company_id, person_id, identification_type_id, identification, is_primary, created_by_user_id
        ) VALUES (p_company_id, p_initial_id, doc.identification_type_id, document, true, p_user_id);
    END IF;

    -- Una coincidencia local jamás autoriza a sobrescribir la ficha o trasladar un documento.
    PERFORM FROM public.person p JOIN public.person_identification i USING (company_id, person_id)
    WHERE p.company_id = p_company_id AND p.person_id = target_id AND p.status = 'A' AND p.person_type = 'N'
      AND i.identification_type_id = doc.identification_type_id AND i.normalized_identification = doc.normalized_identification
      AND (p.first_name, p.middle_name, p.last_name) IS NOT DISTINCT FROM (given_name, middle, surname)
    FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'La identidad no coincide con la ficha local' USING ERRCODE = 'N4002';
    END IF;
    RETURN target_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION nicole_private.setup_representative FROM PUBLIC;

CREATE OR REPLACE FUNCTION nicole_private.write_company_setup(
    p_user_id uuid, p_company_id uuid, p_profile_id uuid, p_changes jsonb,
    p_finish boolean, p_accredited_type_code text, p_accredited_identification text
) RETURNS text LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
    initial_id uuid;
    representative uuid;
    regime_id uuid;
    draft nicole_private.company_setup_form%ROWTYPE;
    f jsonb;
    field text;
    value_json jsonb;
    actor text := p_user_id::text;
    saved_at timestamptz;
BEGIN
    PERFORM nicole_private.require_permission(p_user_id, p_company_id, p_profile_id, 'company.setup');
    -- Mantener el orden cuenta, empresa y sesión del cambio de contexto.
    PERFORM FROM public.app_user WHERE user_id = p_user_id FOR SHARE;
    -- Serializar responsables y volver a comprobar sesión, asignación y permiso después de la espera.
    SELECT representative_id INTO initial_id FROM public.company
    WHERE company_id = p_company_id AND setup_completed_at IS NULL FOR NO KEY UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Configuración ya cerrada' USING ERRCODE = 'N3001'; END IF;
    PERFORM FROM nicole_private.active_sessions s
    JOIN nicole_private.active_user_profiles pr USING (user_id, company_id, profile_id)
    JOIN nicole_private.active_profile_permissions pm USING (profile_id)
    WHERE (s.user_id, s.company_id, s.profile_id) = (p_user_id, p_company_id, p_profile_id)
      AND s.session_scope = 'COMPANY' AND NOT s.must_update AND pm.code = 'company.setup' FOR SHARE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Configuración no autorizada' USING ERRCODE = 'N3001'; END IF;

    BEGIN
        SELECT * INTO STRICT draft FROM nicole_private.company_setup_form
        WHERE company_id = p_company_id;
    EXCEPTION WHEN no_data_found OR too_many_rows THEN
        RAISE EXCEPTION 'Se requiere la matriz con un único punto inicial activo' USING ERRCODE = 'N4003';
    END;
    IF jsonb_typeof(p_changes) IS DISTINCT FROM 'object' THEN
        RAISE EXCEPTION 'Se requiere un objeto de cambios' USING ERRCODE = 'N1001';
    END IF;
    FOR field, value_json IN SELECT * FROM jsonb_each(p_changes) LOOP
        IF NOT draft.form ? field OR (value_json <> 'null'::jsonb AND
           CASE WHEN field IN ('is_accounting_required', 'is_special_taxpayer', 'is_withholding_agent',
                               'is_qualified_artisan', 'replace_representative')
                THEN jsonb_typeof(value_json) <> 'boolean'
                ELSE jsonb_typeof(value_json) <> 'string' OR (p_changes->>field) !~ '[^[:space:]]' END) THEN
            RAISE EXCEPTION 'Campo de configuración desconocido o inválido' USING ERRCODE = 'N1001';
        END IF;
    END LOOP;
    f := draft.form || p_changes;
    IF f->>'establishment_code' !~ '^[0-9]{3}$' OR f->>'emission_point_code' !~ '^[0-9]{3}$'
       OR length(f->>'main_address') > 500 THEN
        RAISE EXCEPTION 'Código o longitud de dirección inválidos' USING ERRCODE = 'N1001';
    END IF;
    regime_id := nicole_private.check_setup_catalogs(f);
    IF p_finish AND (f->>'branch_name' IS NULL OR f->>'branch_phone' IS NULL OR f->>'branch_email' IS NULL
        OR f->>'canton_code' IS NULL OR f->>'emission_point_name' IS NULL OR f->>'main_address' IS NULL
        OR f->>'email' IS NULL) THEN
        RAISE EXCEPTION 'Faltan datos de empresa, matriz o punto de emisión' USING ERRCODE = 'N1001';
    END IF;
    representative := nicole_private.setup_representative(
        p_user_id, p_company_id, initial_id, f, p_finish, p_accredited_type_code, p_accredited_identification);

    saved_at := clock_timestamp();
    UPDATE public.company_branch SET branch_name = f->>'branch_name', phone = f->>'branch_phone',
        email = f->>'branch_email', canton_code = f->>'canton_code', establishment_code = f->>'establishment_code',
        address = CASE WHEN p_finish THEN f->>'main_address' ELSE address END,
        updated_by = actor, updated_at = saved_at
    WHERE company_id = p_company_id AND company_branch_id = draft.company_branch_id AND is_main AND status = 'A';
    IF NOT FOUND THEN RAISE EXCEPTION 'Matriz no disponible' USING ERRCODE = 'N4003'; END IF;
    UPDATE public.company_emission_point SET emission_point_code = f->>'emission_point_code',
        name = f->>'emission_point_name', updated_by = actor, updated_at = saved_at
    WHERE company_branch_id = draft.company_branch_id AND company_emission_point_id = draft.company_emission_point_id
      AND status = 'A';
    IF NOT FOUND THEN RAISE EXCEPTION 'Punto no disponible' USING ERRCODE = 'N4003'; END IF;

    UPDATE public.company SET business_name = f->>'business_name', trade_name = f->>'trade_name',
        main_address = f->>'main_address', email = f->>'email', timezone = f->>'timezone',
        taxpayer_type_id = f->>'taxpayer_type_id', tax_regime_id = regime_id,
        is_accounting_required = (f->>'is_accounting_required')::boolean,
        is_special_taxpayer = (f->>'is_special_taxpayer')::boolean,
        special_taxpayer_resolution = CASE WHEN (f->>'is_special_taxpayer')::boolean THEN f->>'special_taxpayer_resolution' END,
        is_withholding_agent = (f->>'is_withholding_agent')::boolean,
        withholding_agent_resolution = CASE WHEN (f->>'is_withholding_agent')::boolean THEN f->>'withholding_agent_resolution' END,
        is_qualified_artisan = (f->>'is_qualified_artisan')::boolean,
        artisan_qualification = CASE WHEN (f->>'is_qualified_artisan')::boolean THEN f->>'artisan_qualification' END,
        representative_id = representative,
        setup_draft = CASE WHEN NOT p_finish THEN
            (SELECT jsonb_object_agg(key, value) FROM jsonb_each(f)
             WHERE starts_with(key, 'representative_') OR key = 'replace_representative'
                OR (key = 'province_code' AND f->>'canton_code' IS NULL)) END,
        setup_completed_by = CASE WHEN p_finish THEN p_user_id END,
        setup_completed_at = CASE WHEN p_finish THEN saved_at END, updated_by = actor, updated_at = saved_at
    WHERE company_id = p_company_id;
    RETURN CASE WHEN p_finish THEN 'COMPLETED' ELSE 'DRAFT' END;
END;
$$;
REVOKE EXECUTE ON FUNCTION nicole_private.write_company_setup FROM PUBLIC;

CREATE OR REPLACE FUNCTION public.save_company_setup(
    p_user_id uuid, p_company_id uuid, p_profile_id uuid, p_changes jsonb
) RETURNS text LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
    SELECT nicole_private.write_company_setup(p_user_id, p_company_id, p_profile_id, p_changes, false, NULL, NULL);
$$;
REVOKE EXECUTE ON FUNCTION public.save_company_setup FROM PUBLIC;

CREATE OR REPLACE FUNCTION public.complete_company_setup(
    p_user_id uuid, p_company_id uuid, p_profile_id uuid, p_changes jsonb DEFAULT '{}',
    p_accredited_type_code text DEFAULT NULL, p_accredited_identification text DEFAULT NULL
) RETURNS text LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
    SELECT nicole_private.write_company_setup(p_user_id, p_company_id, p_profile_id, p_changes,
                                              true, p_accredited_type_code, p_accredited_identification);
$$;
REVOKE EXECUTE ON FUNCTION public.complete_company_setup FROM PUBLIC;
