CREATE TABLE public.app_user (
    user_id uuid NOT NULL DEFAULT uuidv7(),
    person_id uuid NOT NULL,
    password_hash varchar(500) NOT NULL,
    credential_version uuid NOT NULL DEFAULT gen_random_uuid(),
    email varchar(150) NOT NULL,
    email_verified_at timestamptz(3),
    last_login_at timestamptz(3),
    password_changed_at timestamptz(3),
    failed_login_attempts integer NOT NULL DEFAULT 0,
    locked_until timestamptz(3),
    is_blocked boolean NOT NULL DEFAULT false,
    requires_new_password boolean NOT NULL DEFAULT false,
    must_update boolean NOT NULL DEFAULT false,
    status char(1) NOT NULL DEFAULT 'A',
    created_by varchar(80) NOT NULL,
    created_at timestamptz(0) NOT NULL DEFAULT statement_timestamp(),
    updated_by varchar(80),
    updated_at timestamptz(0),

    CONSTRAINT pk_app_user
        PRIMARY KEY (user_id),
    CONSTRAINT uq_app_user_person
        UNIQUE (person_id),
    CONSTRAINT uq_app_user_email
        UNIQUE (email),
    CONSTRAINT fk_app_user_person
        FOREIGN KEY (person_id)
        REFERENCES public.person (person_id),
    CONSTRAINT fk_app_user_status
        FOREIGN KEY (status)
        REFERENCES public.entity_status (status_code),
    CONSTRAINT ck_app_user_failed_login_attempts
        CHECK (failed_login_attempts >= 0),
    -- El registro normaliza el correo antes de insertarlo. La clave única usa ese mismo valor.
    CONSTRAINT ck_app_user_email
        CHECK (email = lower(email) AND email ~ '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$'),
    CONSTRAINT ck_app_user_password_hash_not_blank
        CHECK (password_hash ~ '[^[:space:]]')
);
