CREATE TABLE public.profile_delegation_audit (
    profile_delegation_audit_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    company_id uuid NOT NULL,
    grantor_profile_id uuid NOT NULL,
    target_profile_id uuid NOT NULL,
    operation_code varchar(20) NOT NULL,
    actor varchar(80) NOT NULL,
    database_user name NOT NULL DEFAULT session_user,
    occurred_at timestamptz(3) NOT NULL DEFAULT clock_timestamp(),

    CONSTRAINT fk_profile_delegation_audit_delegation
        FOREIGN KEY (grantor_profile_id, target_profile_id)
        REFERENCES public.profile_delegation (grantor_profile_id, target_profile_id),
    CONSTRAINT fk_profile_delegation_audit_grantor
        FOREIGN KEY (grantor_profile_id, company_id)
        REFERENCES public.profile (profile_id, company_id),
    CONSTRAINT fk_profile_delegation_audit_target
        FOREIGN KEY (target_profile_id, company_id)
        REFERENCES public.profile (profile_id, company_id),
    CONSTRAINT ck_profile_delegation_audit_operation
        CHECK (operation_code IN ('ASSIGN', 'REVOKE', 'REACTIVATE')),
    CONSTRAINT ck_profile_delegation_audit_actor
        CHECK (actor ~ '[^[:space:]]')
);
