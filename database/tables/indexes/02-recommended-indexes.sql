-- PostgreSQL 18. Ejecutar después de las 32 tablas. Las reglas UNIQUE permanecen en cada tabla.
-- Filiales de una empresa.
CREATE INDEX IF NOT EXISTS ix_company_parent
    ON public.company (parent_company_id) WHERE parent_company_id IS NOT NULL;

-- Vinculaciones de una empresa. La clave única (user_id, company_id) cubre la dirección contraria.
CREATE INDEX IF NOT EXISTS ix_user_company_company
    ON public.user_company (company_id, person_id);

-- Asignaciones consultadas en sentido inverso a sus claves únicas.
CREATE INDEX IF NOT EXISTS ix_user_profile_profile_company_status
    ON public.user_profile (profile_id, company_id, status);
CREATE INDEX IF NOT EXISTS ix_profile_permission_permission
    ON public.profile_permission (permission_id);
CREATE INDEX IF NOT EXISTS ix_profile_delegation_target
    ON public.profile_delegation (company_id, target_profile_id);

-- Invitaciones y notificaciones.
CREATE INDEX IF NOT EXISTS ix_company_invitation_email_pending
    ON public.company_invitation (email, expires_at) WHERE status = 'PENDING';
CREATE INDEX IF NOT EXISTS ix_company_invitation_company_status
    ON public.company_invitation (company_id, status, expires_at DESC, company_invitation_id DESC);
CREATE INDEX IF NOT EXISTS ix_company_invitation_history_invitation
    ON public.company_invitation_history (company_id, company_invitation_id, occurred_at DESC, company_invitation_history_id DESC);
CREATE INDEX IF NOT EXISTS ix_user_notification_user_unread
    ON public.user_notification (user_id, created_at DESC) WHERE read_at IS NULL;

-- La sesión sin revocar ya tiene un índice único por cuenta en la definición de la tabla.
-- Anulación de comprobantes pendientes por cuenta o finalidad.
CREATE INDEX IF NOT EXISTS ix_account_token_pending
    ON public.account_token (user_id, purpose) WHERE used_at IS NULL AND revoked_at IS NULL;

-- Coincidencias entre cédula y RUC en la empresa. La clave de facturación cubre el listado por persona.
CREATE INDEX IF NOT EXISTS ix_person_identification_prefix
    ON public.person_identification (company_id, left(normalized_identification, 10), identification_type_id);

-- Clientes recientes de la empresa.
CREATE INDEX IF NOT EXISTS ix_client_company_status_created
    ON public.client (company_id, status, created_at DESC, client_id DESC);

-- Historial reciente. El identificador ordena los eventos del mismo instante.
CREATE INDEX IF NOT EXISTS ix_person_audit_company_person
    ON public.person_audit (company_id, person_id, occurred_at DESC, person_audit_id DESC);
CREATE INDEX IF NOT EXISTS ix_company_audit_company
    ON public.company_audit (company_id, occurred_at DESC, company_audit_id DESC);
CREATE INDEX IF NOT EXISTS ix_company_hierarchy_audit_company
    ON public.company_hierarchy_audit (company_id, occurred_at DESC, company_hierarchy_audit_id DESC);
CREATE INDEX IF NOT EXISTS ix_user_profile_audit_user_company
    ON public.user_profile_audit (user_id, company_id, occurred_at DESC, user_profile_audit_id DESC);
CREATE INDEX IF NOT EXISTS ix_profile_permission_audit_profile_company
    ON public.profile_permission_audit (profile_id, company_id, occurred_at DESC, profile_permission_audit_id DESC);
CREATE INDEX IF NOT EXISTS ix_profile_delegation_audit_company_grantor
    ON public.profile_delegation_audit (company_id, grantor_profile_id, occurred_at DESC, profile_delegation_audit_id DESC);
CREATE INDEX IF NOT EXISTS ix_user_company_audit_user_company
    ON public.user_company_audit (user_id, company_id, occurred_at DESC, user_company_audit_id DESC);
CREATE INDEX IF NOT EXISTS ix_user_security_audit_user
    ON public.user_security_audit (user_id, occurred_at DESC, user_security_audit_id DESC)
    WHERE user_id IS NOT NULL;
