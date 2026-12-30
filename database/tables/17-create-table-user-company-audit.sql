CREATE TABLE public.user_company_audit (
    user_company_audit_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    user_id uuid NOT NULL,
    company_id uuid NOT NULL,
    operation_code varchar(20) NOT NULL,
    reason varchar(300),
    actor varchar(80) NOT NULL,
    database_user name NOT NULL DEFAULT session_user,
    occurred_at timestamptz(3) NOT NULL DEFAULT clock_timestamp(),

    CONSTRAINT fk_user_company_audit_membership
        FOREIGN KEY (user_id, company_id)
        REFERENCES public.user_company (user_id, company_id),
    CONSTRAINT ck_user_company_audit_operation
        CHECK (operation_code IN ('ASSIGN', 'REVOKE', 'REACTIVATE', 'BLOCK', 'UNBLOCK')),
    CONSTRAINT ck_user_company_audit_reason
        CHECK (reason IS NULL OR reason ~ '[^[:space:]]'),
    CONSTRAINT ck_user_company_audit_actor
        CHECK (actor ~ '[^[:space:]]')
);
