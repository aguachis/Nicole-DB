-- Ejecutar en la base desechable tras instalar todos los índices de PostgreSQL 18.
-- IF NOT EXISTS por sí solo no detecta un índice homónimo con otra definición.
BEGIN;
DO $test$
DECLARE
    mismatches text;
BEGIN
    IF NOT EXISTS (
        SELECT FROM pg_index i WHERE i.indexrelid = to_regclass('public.uq_user_session_unrevoked')
        AND i.indrelid = 'public.user_session'::regclass AND i.indisunique AND i.indisvalid AND i.indisready
        AND pg_get_indexdef(i.indexrelid, 1, true) = 'user_id' AND i.indnkeyatts = 1
        AND pg_get_expr(i.indpred, i.indrelid, true) = 'revoked_at IS NULL'
    ) THEN RAISE EXCEPTION 'Falta la unicidad de sesión por usuario'; END IF;

    WITH expected(table_name, index_name, keys, predicate) AS (VALUES
        ('company', 'ix_company_parent',
         'parent_company_id', 'parent_company_id IS NOT NULL'),
        ('company', 'ix_company_representative',
         'representative_id', 'representative_id IS NOT NULL'),
        ('user_company', 'ix_user_company_company',
         'company_id', NULL),
        ('user_profile', 'ix_user_profile_profile_company_status',
         'profile_id, company_id, status', NULL),
        ('profile_permission', 'ix_profile_permission_permission',
         'permission_id', NULL),
        ('account_token', 'ix_account_token_pending',
         'user_id, purpose', 'used_at IS NULL AND revoked_at IS NULL'),
        ('person_identification', 'ix_person_identification_person',
         'person_id, person_identification_id', NULL),
        ('person_identification', 'ix_person_identification_prefix',
         '"left"((normalized_identification)::text, 10), identification_type_id', NULL),
        ('client', 'ix_client_company_status_created',
         'company_id, status, created_at DESC, client_id DESC', NULL),
        ('client', 'ix_client_person_billing',
         'person_id, default_billing_identification_id', NULL),
        ('company_hierarchy_audit', 'ix_company_hierarchy_audit_company',
         'company_id, occurred_at DESC, company_hierarchy_audit_id DESC', NULL),
        ('user_profile_audit', 'ix_user_profile_audit_user_company',
         'user_id, company_id, occurred_at DESC, user_profile_audit_id DESC', NULL),
        ('profile_permission_audit', 'ix_profile_permission_audit_profile_company',
         'profile_id, company_id, occurred_at DESC, profile_permission_audit_id DESC', NULL),
        ('user_company_audit', 'ix_user_company_audit_user_company',
         'user_id, company_id, occurred_at DESC, user_company_audit_id DESC', NULL),
        ('user_security_audit', 'ix_user_security_audit_user',
         'user_id, occurred_at DESC, user_security_audit_id DESC', 'user_id IS NOT NULL')
    )
    SELECT string_agg(e.index_name, ', ' ORDER BY e.index_name) INTO mismatches
    FROM expected e
    LEFT JOIN pg_index i ON i.indexrelid = to_regclass('public.' || e.index_name)
    WHERE i.indexrelid IS NULL OR NOT i.indisvalid OR NOT i.indisready OR i.indisunique
       OR i.indrelid <> to_regclass('public.' || e.table_name)
       OR split_part(split_part(pg_get_indexdef(i.indexrelid), ' WHERE ', 1), ' USING ', 2) <> 'btree (' || e.keys || ')'
       OR pg_get_expr(i.indpred, i.indrelid, true) IS DISTINCT FROM e.predicate;
    IF mismatches IS NOT NULL THEN
        RAISE EXCEPTION 'Faltan índices secundarios o su definición difiere: %', mismatches;
    END IF;

    -- También compara con las claves primarias, restricciones únicas e índices parciales.
    SELECT string_agg(duplicates.names, ' / ') INTO mismatches FROM (
        SELECT string_agg(indexrelid::regclass::text, ', ') AS names
        FROM pg_index i JOIN pg_class t ON t.oid = i.indrelid
        WHERE t.relnamespace = 'public'::regnamespace
        GROUP BY indrelid, indkey, indnkeyatts, indclass, indcollation, indoption,
                 pg_get_expr(indexprs, indrelid), pg_get_expr(indpred, indrelid)
        HAVING count(*) > 1
    ) duplicates;
    IF mismatches IS NOT NULL THEN
        RAISE EXCEPTION 'Índices duplicados: %', mismatches;
    END IF;
END;
$test$;
ROLLBACK;
