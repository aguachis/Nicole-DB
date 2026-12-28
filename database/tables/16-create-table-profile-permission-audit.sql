CREATE TABLE public.profile_permission_audit (
    profile_permission_audit_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    company_id uuid NOT NULL,
    profile_id uuid NOT NULL,
    permission_id uuid NOT NULL,
    operation_code varchar(20) NOT NULL,
    actor varchar(80) NOT NULL,
    database_user name NOT NULL DEFAULT session_user,
    occurred_at timestamptz(3) NOT NULL DEFAULT clock_timestamp(),

    CONSTRAINT fk_profile_permission_audit_profile_company
        FOREIGN KEY (profile_id, company_id)
        REFERENCES public.profile (profile_id, company_id),
    CONSTRAINT fk_profile_permission_audit_assignment
        FOREIGN KEY (profile_id, permission_id)
        REFERENCES public.profile_permission (profile_id, permission_id),
    CONSTRAINT ck_profile_permission_audit_operation
        CHECK (operation_code IN ('ASSIGN', 'REVOKE', 'REACTIVATE')),
    CONSTRAINT ck_profile_permission_audit_actor
        CHECK (actor ~ '[^[:space:]]')
);
