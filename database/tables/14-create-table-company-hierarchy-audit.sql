CREATE TABLE public.company_hierarchy_audit (
    company_hierarchy_audit_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    company_id uuid NOT NULL REFERENCES public.company (company_id),
    previous_parent_id uuid REFERENCES public.company (company_id),
    new_parent_id uuid REFERENCES public.company (company_id),
    actor varchar(80) NOT NULL,
    database_user name NOT NULL DEFAULT session_user,
    occurred_at timestamptz(3) NOT NULL DEFAULT clock_timestamp(),
    CONSTRAINT ck_company_hierarchy_audit_change
        CHECK (previous_parent_id IS DISTINCT FROM new_parent_id)
);

CREATE INDEX ix_company_hierarchy_audit_company
    ON public.company_hierarchy_audit (company_id, occurred_at);
