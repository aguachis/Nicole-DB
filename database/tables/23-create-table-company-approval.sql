-- Una sola aprobación inicial por empresa. Su ausencia mantiene el bloqueo del alta.
CREATE TABLE public.company_approval (
    company_id uuid NOT NULL,
    approved_by uuid NOT NULL,
    approved_at timestamptz(3) NOT NULL DEFAULT clock_timestamp(),
    database_user name NOT NULL DEFAULT session_user,

    CONSTRAINT pk_company_approval PRIMARY KEY (company_id),
    CONSTRAINT fk_company_approval_company FOREIGN KEY (company_id) REFERENCES public.company (company_id),
    CONSTRAINT fk_company_approval_user FOREIGN KEY (approved_by) REFERENCES public.app_user (user_id),
    CONSTRAINT ck_company_approval_date CHECK (isfinite(approved_at))
);
