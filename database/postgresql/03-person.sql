-- Función interna compartida por registro de empresas, usuarios y clientes.
CREATE OR REPLACE FUNCTION nicole_private.resolve_or_create_person(
    p_company_id uuid, p_type_code text, p_identification text, p_person_type text, p_created_by text,
    p_user_id uuid DEFAULT NULL, p_first_name text DEFAULT NULL, p_middle_name text DEFAULT NULL,
    p_last_name text DEFAULT NULL, p_legal_name text DEFAULT NULL,
    p_trade_name text DEFAULT NULL,
    p_for_user boolean DEFAULT false
) RETURNS TABLE (person_id uuid, person_identification_id bigint)
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
    doc record;
    existing record;
    kind text := upper(btrim(p_person_type));
    doc_code text := upper(btrim(p_type_code));
    given_name text := nullif(btrim(p_first_name), '');
    middle text := nullif(btrim(p_middle_name), '');
    surname text := nullif(btrim(p_last_name), '');
    full_name text := nullif(btrim(p_legal_name), '');
BEGIN
    IF kind IS NULL OR nullif(btrim(p_created_by), '') IS NULL THEN
        RAISE EXCEPTION 'Falta el tipo de persona o el responsable del registro' USING ERRCODE = 'N1001';
    END IF;
    IF p_for_user AND doc_code = 'CONSUMIDOR_FINAL' THEN
        RAISE EXCEPTION 'Consumidor final no identifica al titular de una cuenta' USING ERRCODE = 'N1001';
    END IF;
    SELECT * INTO doc FROM public.validate_identification(doc_code, p_identification, kind);
    PERFORM nicole_private.lock_document(p_company_id, doc_code, doc.normalized_identification);

    SELECT p.person_id, p.person_type, p.status, i.person_identification_id INTO existing
    FROM public.person_identification i JOIN public.person p USING (company_id, person_id)
    WHERE i.company_id = p_company_id AND i.identification_type_id = doc.identification_type_id
      AND i.normalized_identification = doc.normalized_identification FOR SHARE OF p, i;
    IF FOUND THEN
        IF existing.status <> 'A' THEN
            RAISE EXCEPTION 'Persona inactiva' USING ERRCODE = 'N2002';
        ELSIF existing.person_type <> kind THEN
            RAISE EXCEPTION 'El documento corresponde a otro tipo de persona' USING ERRCODE = 'N4003';
        END IF;
        RETURN QUERY SELECT existing.person_id, existing.person_identification_id;
        RETURN;
    END IF;

    IF kind = 'N' AND doc_code <> 'CONSUMIDOR_FINAL' THEN
        IF given_name IS NULL OR surname IS NULL THEN
            RAISE EXCEPTION 'Se requieren nombres y apellidos para una persona natural' USING ERRCODE = 'N1001';
        END IF;
        full_name := coalesce(full_name, concat_ws(' ', given_name, middle, surname));
    ELSIF full_name IS NULL THEN
        RAISE EXCEPTION 'Se requiere el nombre legal o la razón social' USING ERRCODE = 'N1001';
    END IF;
    INSERT INTO public.person AS p (
        company_id, person_type, first_name, middle_name, last_name, legal_name, trade_name, created_by
    ) VALUES (
        p_company_id, kind, given_name, middle, surname, full_name, nullif(btrim(p_trade_name), ''), p_created_by
    ) RETURNING p.person_id INTO person_id;

    INSERT INTO public.person_identification AS i (
        company_id, person_id, identification_type_id, identification, is_primary, created_by_user_id
    ) VALUES (
        p_company_id, person_id, doc.identification_type_id, btrim(p_identification), true, p_user_id
    ) RETURNING i.person_identification_id INTO person_identification_id;
    RETURN NEXT;
END;
$$;
REVOKE EXECUTE ON FUNCTION nicole_private.resolve_or_create_person FROM PUBLIC;

-- El servidor comprueba la titularidad. Solo el titular sin documentos de una
-- empresa adicional puede completar su primera identificación sin una referencia previa.
CREATE OR REPLACE FUNCTION public.add_person_identification(
    p_user_id uuid, p_company_id uuid, p_profile_id uuid, p_person_id uuid,
    p_known_type_code text, p_known_identification text,
    p_new_type_code text, p_new_identification text, p_ownership_confirmed boolean
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
    known record;
    doc record;
    linked record;
    new_id bigint;
    first_document boolean := p_known_type_code IS NULL AND p_known_identification IS NULL;
    kind char(1);
BEGIN
    PERFORM nicole_private.require_permission(p_user_id, p_company_id, p_profile_id, 'client.create');
    IF 'CONSUMIDOR_FINAL' IN (upper(btrim(p_known_type_code)), upper(btrim(p_new_type_code))) THEN
        RAISE EXCEPTION 'Consumidor final no se puede vincular con documentos personales' USING ERRCODE = 'N1001';
    END IF;
    IF p_ownership_confirmed IS NOT TRUE THEN
        RAISE EXCEPTION 'Confirme la titularidad de ambos documentos' USING ERRCODE = 'N4002';
    END IF;
    IF first_document THEN
        SELECT p.person_type INTO kind
        FROM public.person p JOIN public.user_company uc USING (company_id, person_id)
        WHERE p.company_id = p_company_id AND p.person_id = p_person_id AND p.status = 'A'
          AND uc.user_id = p_user_id AND uc.status = 'A' AND NOT uc.is_blocked
        FOR UPDATE OF p;
        IF NOT FOUND OR EXISTS (SELECT FROM public.person_identification
                                WHERE company_id = p_company_id AND person_id = p_person_id) THEN
            RAISE EXCEPTION 'Se requiere el documento de referencia de la persona local' USING ERRCODE = 'N4003';
        END IF;
    ELSE
        SELECT * INTO known FROM public.resolve_person(
            p_user_id, p_company_id, p_profile_id, p_known_type_code, p_known_identification
        );
        IF NOT FOUND OR known.person_id IS DISTINCT FROM p_person_id THEN
            RAISE EXCEPTION 'El documento de referencia no coincide' USING ERRCODE = 'N4003';
        END IF;
        kind := known.person_type;
    END IF;

    SELECT * INTO doc FROM public.validate_identification(p_new_type_code, p_new_identification, kind);
    PERFORM nicole_private.lock_document(p_company_id, upper(btrim(p_new_type_code)), doc.normalized_identification);
    SELECT i.person_id, i.person_identification_id INTO linked
    FROM public.person_identification i
    WHERE i.company_id = p_company_id AND i.identification_type_id = doc.identification_type_id
      AND i.normalized_identification = doc.normalized_identification FOR SHARE;
    IF FOUND THEN
        IF linked.person_id <> p_person_id THEN
            RAISE EXCEPTION 'El documento ya pertenece a otra persona' USING ERRCODE = 'N4001';
        END IF;
        RETURN linked.person_identification_id;
    END IF;
    INSERT INTO public.person_identification (
        company_id, person_id, identification_type_id, identification, is_primary, created_by_user_id
    ) VALUES (
        p_company_id, p_person_id, doc.identification_type_id, btrim(p_new_identification), first_document, p_user_id
    ) RETURNING person_identification_id INTO new_id;
    RETURN new_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.add_person_identification FROM PUBLIC;

-- PATCH local de la ficha de persona. Conserva person_id, identificaciones,
-- la cuenta global y las fichas de otras empresas. El trigger registra person_audit.
CREATE OR REPLACE FUNCTION public.update_person(
    p_user_id uuid, p_company_id uuid, p_profile_id uuid, p_person_id uuid, p_changes jsonb
) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
    current_person public.person%ROWTYPE;
    edited public.person%ROWTYPE;
    changes_name_parts boolean;
BEGIN
    PERFORM nicole_private.require_permission(p_user_id, p_company_id, p_profile_id, 'person.update');
    IF jsonb_typeof(p_changes) IS DISTINCT FROM 'object' THEN
        RAISE EXCEPTION 'Se requiere un objeto de cambios' USING ERRCODE = 'N1001';
    END IF;
    IF (p_changes - ARRAY['first_name','middle_name','last_name','legal_name','trade_name']) <> '{}'::jsonb
       OR EXISTS (
           SELECT FROM jsonb_each(p_changes) j
           WHERE jsonb_typeof(j.value) NOT IN ('null', 'string')
       ) THEN
        RAISE EXCEPTION 'Campo o tipo de dato no permitido' USING ERRCODE = 'N1001';
    END IF;

    SELECT * INTO current_person FROM public.person
    WHERE company_id = p_company_id AND person_id = p_person_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Persona no encontrada en esta empresa' USING ERRCODE = 'N2001';
    ELSIF current_person.status <> 'A' THEN
        RAISE EXCEPTION 'Persona inactiva' USING ERRCODE = 'N2002';
    END IF;

    edited := jsonb_populate_record(current_person, p_changes);
    IF p_changes ? 'first_name' THEN edited.first_name := nullif(btrim(edited.first_name), ''); END IF;
    IF p_changes ? 'middle_name' THEN edited.middle_name := nullif(btrim(edited.middle_name), ''); END IF;
    IF p_changes ? 'last_name' THEN edited.last_name := nullif(btrim(edited.last_name), ''); END IF;
    IF p_changes ? 'legal_name' THEN edited.legal_name := btrim(edited.legal_name); END IF;
    IF p_changes ? 'trade_name' THEN edited.trade_name := nullif(btrim(edited.trade_name), ''); END IF;

    changes_name_parts := p_changes ? 'first_name' OR p_changes ? 'middle_name' OR p_changes ? 'last_name';
    IF changes_name_parts THEN
        IF current_person.person_type <> 'N' THEN
            RAISE EXCEPTION 'Solo las personas naturales admiten nombres y apellidos' USING ERRCODE = 'N1001';
        ELSIF edited.first_name IS NULL OR edited.last_name IS NULL THEN
            RAISE EXCEPTION 'Se requieren nombres y apellidos para una persona natural' USING ERRCODE = 'N1001';
        END IF;
        IF NOT (p_changes ? 'legal_name') THEN
            edited.legal_name := concat_ws(' ', edited.first_name, edited.middle_name, edited.last_name);
        END IF;
    END IF;
    IF edited.legal_name IS NULL OR edited.legal_name !~ '[^[:space:]]' THEN
        RAISE EXCEPTION 'Se requiere el nombre legal o la razón social' USING ERRCODE = 'N1001';
    END IF;

    IF edited IS NOT DISTINCT FROM current_person THEN
        RETURN 'NOOP';
    END IF;
    UPDATE public.person
    SET first_name = edited.first_name, middle_name = edited.middle_name, last_name = edited.last_name,
        legal_name = edited.legal_name, trade_name = edited.trade_name,
        updated_by = p_user_id::text, updated_at = statement_timestamp()
    WHERE company_id = p_company_id AND person_id = p_person_id;
    RETURN 'UPDATE';
END;
$$;
REVOKE EXECUTE ON FUNCTION public.update_person FROM PUBLIC;
