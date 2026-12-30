-- Los intentos con correo desconocido se registran sin guardar el correo introducido.
CREATE TABLE public.user_security_audit (
    user_security_audit_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    user_id uuid REFERENCES public.app_user (user_id),
    company_id uuid,
    profile_id uuid,
    operation_code varchar(32) NOT NULL,
    actor varchar(80) NOT NULL,
    database_user name NOT NULL DEFAULT session_user,
    occurred_at timestamptz(3) NOT NULL DEFAULT clock_timestamp(),

    CONSTRAINT ck_user_security_audit_operation
        CHECK (operation_code IN (
            'LOGIN_SUCCESS', 'LOGIN_FAILED', 'LOGOUT', 'SESSION_REVOKED', 'CONTEXT_CHANGED',
            'TEMPORARY_LOCK', 'BLOCK', 'UNBLOCK', 'PASSWORD_CHANGED',
            'PASSWORD_RESET_REQUESTED', 'PASSWORD_RESET', 'EMAIL_VERIFIED'
        )),
    CONSTRAINT ck_user_security_audit_account
        CHECK (user_id IS NOT NULL OR operation_code = 'LOGIN_FAILED'),
    CONSTRAINT fk_user_security_audit_membership
        FOREIGN KEY (user_id, company_id) REFERENCES public.user_company (user_id, company_id),
    CONSTRAINT fk_user_security_audit_profile
        FOREIGN KEY (profile_id, company_id) REFERENCES public.profile (profile_id, company_id),
    CONSTRAINT ck_user_security_audit_company
        CHECK ((company_id IS NULL) = (profile_id IS NULL)
               AND (company_id IS NULL OR operation_code IN ('LOGOUT', 'SESSION_REVOKED', 'CONTEXT_CHANGED'))),
    CONSTRAINT ck_user_security_audit_actor
        CHECK (actor ~ '[^[:space:]]')
);
