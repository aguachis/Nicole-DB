-- La expresión de normalización coincide con la columna generada de person_identification.
CREATE OR REPLACE FUNCTION public.validate_identification(
    p_type_code text, p_identification text, p_person_type text DEFAULT NULL
) RETURNS TABLE (identification_type_id char(2), normalized_identification text)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
    kind text := upper(btrim(p_person_type));
    doc public.identification_type%ROWTYPE;
BEGIN
    normalized_identification := upper(translate(p_identification, ' -.', ''));
    IF nullif(btrim(p_type_code), '') IS NULL OR nullif(normalized_identification, '') IS NULL
       OR length(p_identification) > 20 OR length(normalized_identification) > 20 THEN
        RAISE EXCEPTION 'Se requiere tipo y documento de hasta 20 caracteres' USING ERRCODE = 'N1001';
    END IF;

    SELECT * INTO doc FROM public.identification_type WHERE code = upper(btrim(p_type_code));
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Tipo de identificación desconocido' USING ERRCODE = 'N1002';
    ELSIF doc.status <> 'A' THEN
        RAISE EXCEPTION 'Tipo de identificación inactivo' USING ERRCODE = 'N2002';
    END IF;
    IF length(normalized_identification) NOT BETWEEN doc.min_length AND doc.max_length
       OR normalized_identification !~ '^[A-Z0-9]+$'
       OR (doc.is_numeric_only AND normalized_identification !~ '^[0-9]+$') THEN
        RAISE EXCEPTION 'Longitud o formato de identificación inválido' USING ERRCODE = 'N1001';
    END IF;
    IF kind IS NOT NULL AND (
        NOT EXISTS (SELECT FROM public.person_type WHERE person_type_id = kind AND status = 'A')
        OR (kind = 'N' AND NOT doc.allows_natural_person)
        OR (kind IN ('J','P') AND NOT doc.allows_legal_entity)
    ) THEN
        RAISE EXCEPTION 'Tipo de persona inactivo o incompatible con el documento' USING ERRCODE = 'N1001';
    END IF;
    identification_type_id := doc.identification_type_id;
    RETURN NEXT;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.validate_identification FROM PUBLIC;

-- Una cédula y un RUC potencialmente relacionados comparten bloqueo incluso antes de existir.
CREATE OR REPLACE FUNCTION nicole_private.lock_document(p_code text, p_value text)
RETURNS void LANGUAGE sql SET search_path = pg_catalog, pg_temp
AS $$
    SELECT pg_advisory_xact_lock(hashtextextended(
        CASE WHEN p_code IN ('CEDULA', 'RUC') THEN 'CI:' || left(p_value, 10)
             ELSE p_code || ':' || p_value END, 0));
$$;
REVOKE EXECUTE ON FUNCTION nicole_private.lock_document FROM PUBLIC;

-- Búsqueda por prefijo para detectar coincidencias entre cédula y RUC.
CREATE INDEX IF NOT EXISTS ix_person_identification_prefix
    ON public.person_identification (left(normalized_identification, 10), identification_type_id);

-- Proteger también las escrituras directas. Un parecido entre documentos solo bloquea
-- el alta de otra persona natural, nunca autoriza a vincular identidades.
CREATE OR REPLACE FUNCTION nicole_private.check_person_document()
RETURNS trigger LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
    kind text;
    doc_code text;
    normalized text;
BEGIN
    SELECT person_type INTO kind FROM public.person
    WHERE person_id = NEW.person_id AND status = 'A' FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Persona inexistente o inactiva' USING ERRCODE = 'N2002';
    END IF;
    SELECT code INTO doc_code FROM public.identification_type
    WHERE identification_type_id = NEW.identification_type_id FOR SHARE;
    SELECT v.normalized_identification INTO normalized
    FROM public.validate_identification(doc_code, NEW.identification, kind) v;
    PERFORM nicole_private.lock_document(doc_code, normalized);

    IF kind = 'N' AND doc_code IN ('CEDULA', 'RUC') AND EXISTS (
        SELECT FROM public.person_identification i
        JOIN public.identification_type t USING (identification_type_id)
        JOIN public.person p USING (person_id)
        WHERE t.code = CASE doc_code WHEN 'CEDULA' THEN 'RUC' ELSE 'CEDULA' END
          AND left(i.normalized_identification, 10) = left(normalized, 10)
          AND p.person_type = 'N' AND p.person_id <> NEW.person_id
    ) THEN
        RAISE EXCEPTION 'Posible coincidencia cédula/RUC. Verifique la identidad y vincule el documento a la persona existente'
            USING ERRCODE = 'N4002';
    END IF;
    RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION nicole_private.check_person_document FROM PUBLIC;

CREATE OR REPLACE TRIGGER check_person_document
BEFORE INSERT OR UPDATE OF person_id, identification_type_id, identification
ON public.person_identification FOR EACH ROW EXECUTE FUNCTION nicole_private.check_person_document();

CREATE OR REPLACE FUNCTION public.resolve_person(
    p_user_id uuid, p_company_id uuid, p_profile_id uuid,
    p_type_code text, p_identification text
) RETURNS TABLE (
    person_id uuid, person_type char(1), legal_name varchar, trade_name varchar,
    person_identification_id bigint, identification_type_code varchar,
    identification varchar, is_billing_allowed boolean
)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
    doc record;
    person_status char(1);
BEGIN
    PERFORM nicole_private.require_permission(p_user_id, p_company_id, p_profile_id, 'client.create');
    SELECT * INTO doc FROM public.validate_identification(p_type_code, p_identification);
    SELECT p.person_id, p.person_type, p.legal_name, p.trade_name, p.status,
           i.person_identification_id, t.code, i.identification, t.is_billing_allowed
    INTO person_id, person_type, legal_name, trade_name, person_status,
         person_identification_id, identification_type_code, identification, is_billing_allowed
    FROM public.person_identification i
    JOIN public.person p ON p.person_id = i.person_id
    JOIN public.identification_type t ON t.identification_type_id = i.identification_type_id
    WHERE i.identification_type_id = doc.identification_type_id
      AND i.normalized_identification = doc.normalized_identification;
    IF NOT FOUND THEN
        RETURN;
    ELSIF person_status <> 'A' THEN
        RAISE EXCEPTION 'Persona inactiva' USING ERRCODE = 'N2002';
    END IF;
    RETURN NEXT;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.resolve_person FROM PUBLIC;
