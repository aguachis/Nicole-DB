-- El UUID es interno. La credencial rota al cambiar de ámbito o de perfil.
CREATE TABLE public.user_session (
    user_session_id uuid NOT NULL DEFAULT uuidv7(),
    user_id uuid NOT NULL,
    session_scope text NOT NULL,
    company_id uuid,
    profile_id uuid,
    profile_withdrawn boolean NOT NULL DEFAULT false,
    token_hash bytea NOT NULL,
    created_at timestamptz(3) NOT NULL DEFAULT statement_timestamp(),
    last_seen_at timestamptz(3),
    expires_at timestamptz(3) NOT NULL,
    revoked_at timestamptz(3),
    revoked_by uuid REFERENCES public.app_user (user_id),
    revocation_code varchar(16),

    CONSTRAINT pk_user_session PRIMARY KEY (user_session_id),
    CONSTRAINT uq_user_session_token_hash UNIQUE (token_hash),
    CONSTRAINT ck_user_session_token_hash CHECK (octet_length(token_hash) = 32),
    CONSTRAINT fk_user_session_user FOREIGN KEY (user_id) REFERENCES public.app_user (user_id),
    CONSTRAINT ck_user_session_scope CHECK (
        (session_scope = 'PERSONAL' AND company_id IS NULL AND profile_id IS NULL AND NOT profile_withdrawn)
        OR (session_scope = 'COMPANY' AND company_id IS NOT NULL AND profile_id IS NOT NULL)
    ),
    CONSTRAINT fk_user_session_assignment FOREIGN KEY (user_id, profile_id)
        REFERENCES public.user_profile (user_id, profile_id),
    CONSTRAINT fk_user_session_profile_company FOREIGN KEY (profile_id, company_id)
        REFERENCES public.profile (profile_id, company_id),
    CONSTRAINT ck_user_session_period CHECK (isfinite(created_at) AND isfinite(expires_at) AND expires_at > created_at),
    CONSTRAINT ck_user_session_activity CHECK (last_seen_at >= created_at AND last_seen_at < expires_at),
    CONSTRAINT ck_user_session_revoked CHECK (isfinite(revoked_at) AND revoked_at >= created_at),
    CONSTRAINT ck_user_session_revocation CHECK (
        (revoked_at IS NOT NULL OR (revoked_by IS NULL AND revocation_code IS NULL))
        AND (revocation_code IS NULL OR revocation_code = 'SESSION_REVOKED'
             OR (revocation_code = 'LOGOUT' AND revoked_by IS NOT DISTINCT FROM user_id))
    )
);

-- La apertura cierra también la fila anterior si ya venció. La exclusividad es global.
CREATE UNIQUE INDEX uq_user_session_unrevoked
    ON public.user_session (user_id) WHERE revoked_at IS NULL;
