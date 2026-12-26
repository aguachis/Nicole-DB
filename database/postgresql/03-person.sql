-- Función interna compartida por registro de empresas, usuarios y clientes.
CREATE OR REPLACE FUNCTION nicole_private.resolve_or_create_person(
    p_type_code text, p_identification text, p_person_type text, p_created_by text,
    p_user_id uuid DEFAULT NULL, p_first_name text DEFAULT NULL, p_middle_name text DEFAULT NULL,
    p_last_name text DEFAULT NULL, p_legal_name text DEFAULT NULL,
    p_trade_name text DEFAULT NULL, p_person_phone text DEFAULT NULL,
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
    PERFORM nicole_private.lock_document(doc_code, doc.normalized_identification);

    SELECT p.person_id, p.person_type, p.status, i.person_identification_id INTO existing
    FROM public.person_identification i JOIN public.person p ON p.person_id = i.person_id
    WHERE i.identification_type_id = doc.identification_type_id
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
        person_type, first_name, middle_name, last_name, legal_name, trade_name, phone, created_by
    ) VALUES (
        kind, given_name, middle, surname, full_name, nullif(btrim(p_trade_name), ''),
        nullif(btrim(p_person_phone), ''), p_created_by
    ) RETURNING p.person_id INTO person_id;

    INSERT INTO public.person_identification AS i (
        person_id, identification_type_id, identification, is_primary, created_by_user_id
    ) VALUES (
        person_id, doc.identification_type_id, btrim(p_identification), true, p_user_id
    ) RETURNING i.person_identification_id INTO person_identification_id;
    RETURN NEXT;
END;
$$;
REVOKE EXECUTE ON FUNCTION nicole_private.resolve_or_create_person FROM PUBLIC;

-- El backend confirma la titularidad de ambos documentos antes de llamar a esta operación.
-- El documento conocido debe coincidir exactamente con la persona indicada.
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
BEGIN
    PERFORM nicole_private.require_permission(p_user_id, p_company_id, p_profile_id, 'client.create');
    IF 'CONSUMIDOR_FINAL' IN (upper(btrim(p_known_type_code)), upper(btrim(p_new_type_code))) THEN
        RAISE EXCEPTION 'Consumidor final no se puede vincular con documentos personales' USING ERRCODE = 'N1001';
    END IF;
    IF p_ownership_confirmed IS NOT TRUE THEN
        RAISE EXCEPTION 'Confirme la titularidad de ambos documentos' USING ERRCODE = 'N4002';
    END IF;
    SELECT * INTO known FROM public.resolve_person(
        p_user_id, p_company_id, p_profile_id, p_known_type_code, p_known_identification
    );
    IF NOT FOUND OR known.person_id IS DISTINCT FROM p_person_id THEN
        RAISE EXCEPTION 'El documento de referencia no coincide' USING ERRCODE = 'N4003';
    END IF;

    SELECT * INTO doc FROM public.validate_identification(
        p_new_type_code, p_new_identification, known.person_type
    );
    PERFORM nicole_private.lock_document(upper(btrim(p_new_type_code)), doc.normalized_identification);
    SELECT i.person_id, i.person_identification_id INTO linked
    FROM public.person_identification i
    WHERE i.identification_type_id = doc.identification_type_id
      AND i.normalized_identification = doc.normalized_identification FOR SHARE;
    IF FOUND THEN
        IF linked.person_id <> p_person_id THEN
            RAISE EXCEPTION 'El documento ya pertenece a otra persona' USING ERRCODE = 'N4001';
        END IF;
        RETURN linked.person_identification_id;
    END IF;
    INSERT INTO public.person_identification (
        person_id, identification_type_id, identification, is_primary, created_by_user_id
    ) VALUES (
        p_person_id, doc.identification_type_id, btrim(p_new_identification), false, p_user_id
    ) RETURNING person_identification_id INTO new_id;
    RETURN new_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.add_person_identification FROM PUBLIC;
