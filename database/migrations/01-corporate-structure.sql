-- psql, una sola vez sobre la instalación anterior de 15 tablas. Ejecutar como propietario.
\set ON_ERROR_STOP on
BEGIN;
SET LOCAL lock_timeout = '10s';
LOCK TABLE public.company, public.app_user, public.user_profile, public.user_profile_audit
    IN ACCESS EXCLUSIVE MODE;

-- Con una única matriz por empresa, todo nodo válido debe ser alcanzable desde alguna raíz.
DO $$
BEGIN
    IF EXISTS (
        WITH RECURSIVE reachable AS (
            SELECT company_id FROM public.company WHERE parent_company_id IS NULL
            UNION ALL
            SELECT c.company_id FROM public.company c JOIN reachable r ON c.parent_company_id = r.company_id
        )
        SELECT FROM public.company c WHERE NOT EXISTS (
            SELECT FROM reachable r WHERE r.company_id = c.company_id
        )
    ) THEN
        RAISE EXCEPTION 'Corrija los ciclos de empresas antes de migrar' USING ERRCODE = 'N4003';
    END IF;
END;
$$;

\ir ../tables/07-create-table-user-company.sql
\ir ../tables/14-create-table-company-hierarchy-audit.sql
CREATE INDEX ix_company_parent ON public.company (parent_company_id)
    WHERE parent_company_id IS NOT NULL;

-- Mantener la suspensión y el bloqueo originales en la cuenta global.
INSERT INTO public.user_company (user_id, company_id, created_by, created_at)
SELECT user_id, company_id, created_by, created_at FROM public.app_user;

ALTER TABLE public.user_profile
    ADD CONSTRAINT fk_user_profile_user_company FOREIGN KEY (user_id, company_id)
    REFERENCES public.user_company (user_id, company_id);
ALTER TABLE public.user_profile_audit
    ADD CONSTRAINT fk_user_profile_audit_user_company FOREIGN KEY (user_id, company_id)
    REFERENCES public.user_company (user_id, company_id);

\ir ../seeds/01-seed-base-permissions.sql
\ir ../postgresql/01-authorization.sql
\ir ../postgresql/04-registration.sql
\ir ../postgresql/06-company-access.sql
\ir ../postgresql/07-company-hierarchy.sql

DO $$
BEGIN
    IF EXISTS (
        SELECT user_id, company_id FROM public.app_user
        EXCEPT
        SELECT user_id, company_id FROM public.user_company
    ) THEN
        RAISE EXCEPTION 'Existen cuentas sin migrar';
    END IF;
END;
$$;
ALTER TABLE public.user_profile DROP CONSTRAINT fk_user_profile_app_user_company;
ALTER TABLE public.user_profile_audit DROP CONSTRAINT fk_user_profile_audit_app_user_company;
DROP FUNCTION IF EXISTS nicole_private.insert_user(uuid, uuid, uuid, text, text, text, text);
ALTER TABLE public.app_user DROP COLUMN company_id;
COMMIT;
