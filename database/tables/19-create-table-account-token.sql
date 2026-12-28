-- Un comprobante de un solo uso tiene exactamente una finalidad. Las sesiones se guardan aparte.
CREATE TABLE public.account_token (
    account_token_id uuid NOT NULL DEFAULT uuidv7(),
    user_id uuid NOT NULL,
    purpose varchar(24) NOT NULL,
    token_hash bytea NOT NULL,
    created_at timestamptz(3) NOT NULL DEFAULT statement_timestamp(),
    expires_at timestamptz(3) NOT NULL,
    used_at timestamptz(3),
    revoked_at timestamptz(3),

    CONSTRAINT pk_account_token PRIMARY KEY (account_token_id),
    CONSTRAINT fk_account_token_user FOREIGN KEY (user_id) REFERENCES public.app_user (user_id),
    CONSTRAINT uq_account_token_hash UNIQUE (token_hash),
    CONSTRAINT ck_account_token_purpose
        CHECK (purpose IN ('SELECT_PROFILE', 'PASSWORD_CHANGE', 'PASSWORD_RESET', 'EMAIL_VERIFICATION')),
    CONSTRAINT ck_account_token_hash CHECK (octet_length(token_hash) = 32),
    CONSTRAINT ck_account_token_period
        CHECK (isfinite(created_at) AND isfinite(expires_at) AND expires_at > created_at),
    CONSTRAINT ck_account_token_used CHECK (used_at >= created_at AND used_at < expires_at),
    CONSTRAINT ck_account_token_revoked CHECK (isfinite(revoked_at) AND revoked_at >= created_at),
    CONSTRAINT ck_account_token_outcome CHECK (used_at IS NULL OR revoked_at IS NULL)
);
