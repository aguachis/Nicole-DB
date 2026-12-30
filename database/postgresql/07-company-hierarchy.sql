-- AFTER permite comprobar la jerarquía final también en sentencias de varias filas.
-- FOR SHARE impide que otra transacción cambie un antecesor mientras se valida la cadena.
CREATE OR REPLACE FUNCTION nicole_private.check_company_hierarchy()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
    previous_id uuid;
    ancestor_id uuid := NEW.parent_company_id;
    visited uuid[] := ARRAY[NEW.company_id];
    responsible text;
BEGIN
    IF TG_OP = 'UPDATE' THEN
        previous_id := OLD.parent_company_id;
        responsible := NEW.updated_by;
    ELSE
        responsible := NEW.created_by;
    END IF;
    IF previous_id IS NOT DISTINCT FROM NEW.parent_company_id THEN RETURN NULL; END IF;

    WHILE ancestor_id IS NOT NULL LOOP
        IF ancestor_id = ANY(visited) THEN
            RAISE EXCEPTION 'La relación de empresas forma un ciclo' USING ERRCODE = 'N4003';
        END IF;
        visited := array_append(visited, ancestor_id);
        SELECT c.parent_company_id INTO ancestor_id
        FROM public.company c WHERE c.company_id = ancestor_id FOR SHARE;
    END LOOP;
    INSERT INTO public.company_hierarchy_audit (company_id, previous_parent_id, new_parent_id, actor)
    VALUES (NEW.company_id, previous_id, NEW.parent_company_id,
            CASE WHEN responsible ~ '[^[:space:]]' THEN responsible ELSE session_user::text END);
    RETURN NULL;
END;
$$;
REVOKE EXECUTE ON FUNCTION nicole_private.check_company_hierarchy FROM PUBLIC;

CREATE OR REPLACE TRIGGER check_company_hierarchy
AFTER INSERT OR UPDATE OF parent_company_id ON public.company
FOR EACH ROW EXECUTE FUNCTION nicole_private.check_company_hierarchy();

-- Solo tras autorizar la raíz de la sesión, comprobar los otros extremos sin cambiar de sesión.
CREATE OR REPLACE FUNCTION nicole_private.has_hierarchy_permission(
    p_user_id uuid, p_company_id uuid, p_profile_id uuid, p_code text
) RETURNS boolean LANGUAGE sql STABLE SET search_path = pg_catalog, pg_temp
AS $$
    SELECT EXISTS (
        SELECT FROM nicole_private.active_user_profiles p
        JOIN nicole_private.active_profile_permissions pm USING (profile_id)
        WHERE (p.user_id, p.company_id, p.profile_id) = (p_user_id, p_company_id, p_profile_id)
          AND pm.code = p_code
    );
$$;
REVOKE EXECUTE ON FUNCTION nicole_private.has_hierarchy_permission FROM PUBLIC;

-- La empresa activa es la filial. El mismo actor debe poder gestionar cada extremo afectado.
CREATE OR REPLACE FUNCTION public.set_company_parent(
    p_user_id uuid, p_company_id uuid, p_profile_id uuid,
    p_parent_company_id uuid, p_parent_profile_id uuid DEFAULT NULL, p_previous_parent_profile_id uuid DEFAULT NULL
) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
    previous_id uuid;
BEGIN
    -- Serializar los cambios de matriz antes de bloquear filas en distinto orden.
    PERFORM pg_advisory_xact_lock(hashtextextended('nicole.company.parent', 0));
    PERFORM nicole_private.require_permission(p_user_id, p_company_id, p_profile_id, 'company.hierarchy.manage');
    SELECT c.parent_company_id INTO STRICT previous_id FROM public.company c
    WHERE c.company_id = p_company_id FOR UPDATE;
    IF previous_id IS NOT DISTINCT FROM p_parent_company_id THEN RETURN 'NOOP'; END IF;
    IF (previous_id IS NOT NULL AND NOT nicole_private.has_hierarchy_permission(
            p_user_id, previous_id, p_previous_parent_profile_id, 'company.hierarchy.manage'))
       OR (p_parent_company_id IS NOT NULL AND NOT nicole_private.has_hierarchy_permission(
            p_user_id, p_parent_company_id, p_parent_profile_id, 'company.hierarchy.manage')) THEN
        RAISE EXCEPTION 'Falta autorización en una matriz' USING ERRCODE = 'N3001';
    END IF;
    UPDATE public.company SET parent_company_id = p_parent_company_id,
        updated_by = p_user_id::text, updated_at = statement_timestamp()
    WHERE company_id = p_company_id;
    RETURN CASE WHEN previous_id IS NULL THEN 'LINK'
                WHEN p_parent_company_id IS NULL THEN 'UNLINK' ELSE 'REPARENT' END;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.set_company_parent FROM PUBLIC;

-- Una rama queda oculta si falta autorización en cualquier nivel. La raíz no expone su matriz.
CREATE OR REPLACE FUNCTION public.get_company_hierarchy(
    p_user_id uuid, p_company_id uuid, p_profile_id uuid,
    p_descendant_profile_ids uuid[] DEFAULT '{}'
) RETURNS TABLE (company_id uuid, parent_company_id uuid, business_name varchar, depth integer)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
BEGIN
    PERFORM nicole_private.require_permission(p_user_id, p_company_id, p_profile_id, 'company.hierarchy.read');
    RETURN QUERY
    WITH RECURSIVE tree AS (
        SELECT c.company_id, NULL::uuid AS parent_company_id, c.business_name, 0 AS depth
        FROM public.company c WHERE c.company_id = p_company_id
        UNION ALL
        SELECT c.company_id, c.parent_company_id, c.business_name, t.depth + 1
        FROM tree t JOIN public.company c ON c.parent_company_id = t.company_id
        WHERE EXISTS (
            SELECT FROM public.profile chosen
            WHERE chosen.company_id = c.company_id AND chosen.profile_id = ANY(p_descendant_profile_ids)
              AND nicole_private.has_hierarchy_permission(p_user_id, c.company_id, chosen.profile_id, 'company.hierarchy.read')
        )
    )
    SELECT t.company_id, t.parent_company_id, t.business_name, t.depth FROM tree t
    ORDER BY t.depth, t.business_name, t.company_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.get_company_hierarchy FROM PUBLIC;
