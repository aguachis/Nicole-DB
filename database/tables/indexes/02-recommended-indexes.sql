-- PostgreSQL 18. Ejecutar después de las 24 tablas. Las reglas UNIQUE permanecen en cada tabla.
-- Empresas, filiales y empresas de un representante.
CREATE INDEX IF NOT EXISTS ix_company_parent
    ON public.company (parent_company_id) WHERE parent_company_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS ix_company_representative
    ON public.company (representative_id) WHERE representative_id IS NOT NULL;

-- Vinculaciones de una empresa. La clave única (user_id, company_id) cubre la dirección contraria.
CREATE INDEX IF NOT EXISTS ix_user_company_company
    ON public.user_company (company_id);

-- Asignaciones consultadas en sentido inverso a sus claves únicas.
CREATE INDEX IF NOT EXISTS ix_user_profile_profile_company_status
    ON public.user_profile (profile_id, company_id, status);
CREATE INDEX IF NOT EXISTS ix_profile_permission_permission
    ON public.profile_permission (permission_id);

-- La sesión sin revocar ya tiene un índice único por cuenta en la definición de la tabla.
-- Anulación de comprobantes pendientes por cuenta o finalidad.
CREATE INDEX IF NOT EXISTS ix_account_token_pending
    ON public.account_token (user_id, purpose) WHERE used_at IS NULL AND revoked_at IS NULL;

-- Documentos de una persona, incluidos los secundarios, y coincidencias entre cédula y RUC.
CREATE INDEX IF NOT EXISTS ix_person_identification_person
    ON public.person_identification (person_id, person_identification_id);
CREATE INDEX IF NOT EXISTS ix_person_identification_prefix
    ON public.person_identification (left(normalized_identification, 10), identification_type_id);

-- Clientes recientes de la empresa y referencias por persona y documento de facturación.
CREATE INDEX IF NOT EXISTS ix_client_company_status_created
    ON public.client (company_id, status, created_at DESC, client_id DESC);
CREATE INDEX IF NOT EXISTS ix_client_person_billing
    ON public.client (person_id, default_billing_identification_id);

-- Historial reciente. El identificador ordena los eventos del mismo instante.
CREATE INDEX IF NOT EXISTS ix_company_hierarchy_audit_company
    ON public.company_hierarchy_audit (company_id, occurred_at DESC, company_hierarchy_audit_id DESC);
CREATE INDEX IF NOT EXISTS ix_user_profile_audit_user_company
    ON public.user_profile_audit (user_id, company_id, occurred_at DESC, user_profile_audit_id DESC);
CREATE INDEX IF NOT EXISTS ix_profile_permission_audit_profile_company
    ON public.profile_permission_audit (profile_id, company_id, occurred_at DESC, profile_permission_audit_id DESC);
CREATE INDEX IF NOT EXISTS ix_user_company_audit_user_company
    ON public.user_company_audit (user_id, company_id, occurred_at DESC, user_company_audit_id DESC);
CREATE INDEX IF NOT EXISTS ix_user_security_audit_user
    ON public.user_security_audit (user_id, occurred_at DESC, user_security_audit_id DESC)
    WHERE user_id IS NOT NULL;
