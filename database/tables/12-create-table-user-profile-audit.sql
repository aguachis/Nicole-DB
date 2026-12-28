CREATE TABLE public.user_profile_audit (
    user_profile_audit_id bigint GENERATED ALWAYS AS IDENTITY,
    user_id uuid NOT NULL,
    company_id uuid NOT NULL,
    profile_id uuid NOT NULL,
    operation_code varchar(20) NOT NULL,
    actor varchar(80) NOT NULL,
    database_user name NOT NULL DEFAULT session_user,
    occurred_at timestamptz(3) NOT NULL DEFAULT clock_timestamp(),

    CONSTRAINT pk_user_profile_audit
        PRIMARY KEY (user_profile_audit_id),
    CONSTRAINT fk_user_profile_audit_user_profile
        FOREIGN KEY (user_id, profile_id)
        REFERENCES public.user_profile (user_id, profile_id),
    CONSTRAINT fk_user_profile_audit_user_company
        FOREIGN KEY (user_id, company_id)
        REFERENCES public.user_company (user_id, company_id),
    CONSTRAINT fk_user_profile_audit_profile_company
        FOREIGN KEY (profile_id, company_id)
        REFERENCES public.profile (profile_id, company_id),
    CONSTRAINT ck_user_profile_audit_operation_code
        CHECK (operation_code IN ('ASSIGN', 'REVOKE', 'REACTIVATE')),
    CONSTRAINT ck_user_profile_audit_actor_not_blank
        CHECK (actor ~ '[^[:space:]]')
);
