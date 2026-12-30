-- La clave del catálogo nunca se interpola en SQL. Solo dos consultas admiten un filtro padre.
CREATE OR REPLACE FUNCTION public.list_public_catalog(
    p_catalog text, p_parent text DEFAULT NULL, p_include_inactive boolean DEFAULT false
) RETURNS TABLE (value text, label text, status text, description text, code text)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
    catalog_key text := upper(btrim(p_catalog));
    parent_key text := upper(btrim(p_parent));
BEGIN
    IF catalog_key IS NULL OR catalog_key NOT IN
       ('IDENTIFICATION','PROVINCE','CANTON','TAXPAYER_TYPE','TAX_REGIME')
       OR (catalog_key = 'CANTON' AND coalesce(parent_key, '') !~ '^[0-9]{2}$')
       OR (catalog_key = 'TAX_REGIME' AND coalesce(parent_key, '') NOT IN ('N','S'))
       OR (catalog_key NOT IN ('CANTON','TAX_REGIME') AND p_parent IS NOT NULL) THEN
        RAISE EXCEPTION 'Catálogo público o filtro inválido' USING ERRCODE = 'N1001';
    END IF;

    RETURN QUERY
    SELECT item.* FROM (
        SELECT i.identification_type_id::text, i.name::text, i.status::text, i.description::text, i.code::text
        FROM public.identification_type i
        WHERE catalog_key = 'IDENTIFICATION' AND i.allows_natural_person AND i.code <> 'CONSUMIDOR_FINAL'
        UNION ALL
        SELECT pr.province_code, pr.name, pr.status, NULL, pr.province_code
        FROM public.province pr WHERE catalog_key = 'PROVINCE'
        UNION ALL
        SELECT ca.canton_code, ca.name, CASE WHEN pr.status = 'A' THEN ca.status::text ELSE 'I' END,
               NULL, ca.canton_code
        FROM public.canton ca JOIN public.province pr USING (province_code)
        WHERE catalog_key = 'CANTON' AND ca.province_code = parent_key
        UNION ALL
        SELECT t.taxpayer_type_id, t.name, t.status, t.description, t.taxpayer_type_id
        FROM public.taxpayer_type t WHERE catalog_key = 'TAXPAYER_TYPE'
        UNION ALL
        SELECT r.tax_regime_id::text, r.name,
               CASE WHEN t.status = 'A' AND tr.status = 'A' THEN r.status::text ELSE 'I' END,
               r.description, r.code
        FROM public.taxpayer_type_regime tr
        JOIN public.taxpayer_type t USING (taxpayer_type_id)
        JOIN public.tax_regime r USING (tax_regime_id)
        WHERE catalog_key = 'TAX_REGIME' AND tr.taxpayer_type_id = parent_key
    ) item(value, label, status, description, code)
    WHERE item.status = 'A' OR p_include_inactive
    ORDER BY item.label, item.value;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.list_public_catalog FROM PUBLIC;

CREATE OR REPLACE FUNCTION public.list_session_catalog(
    p_session_hash bytea, p_catalog text, p_include_inactive boolean DEFAULT false
) RETURNS TABLE (value text, label text, status text, description text, code text)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
BEGIN
    IF NOT EXISTS (SELECT FROM nicole_private.active_sessions s
                   WHERE s.token_hash = p_session_hash AND NOT s.must_update) THEN
        RAISE EXCEPTION 'Se requiere una sesión vigente con datos confirmados' USING ERRCODE = 'N3001';
    END IF;
    CASE upper(btrim(p_catalog))
    WHEN 'PERSON_TYPE' THEN
        RETURN QUERY SELECT t.person_type_id::text, t.name::text, t.status::text,
                            t.description::text, t.person_type_id::text
        FROM public.person_type t WHERE t.status = 'A' OR p_include_inactive
        ORDER BY t.name, t.person_type_id;
    WHEN 'STATUS' THEN
        -- El valor I es una opción vigente si la fila de catálogo sigue activa.
        RETURN QUERY SELECT s.status_code::text, s.status_name::text,
                            CASE WHEN s.is_active THEN 'A' ELSE 'I' END,
                            s.status_description::text, s.status_code::text
        FROM public.entity_status s WHERE s.is_active OR p_include_inactive
        ORDER BY s.sort_order, s.status_name, s.status_code;
    ELSE
        RAISE EXCEPTION 'Catálogo de sesión inválido' USING ERRCODE = 'N1001';
    END CASE;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.list_session_catalog FROM PUBLIC;
