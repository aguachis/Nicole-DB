CREATE TABLE public.app_user (
    user_id uuid NOT NULL DEFAULT uuidv7(),
    person_id uuid NOT NULL,
    company_id uuid NOT NULL,
    username varchar(80),
    password_hash varchar(500) NOT NULL,
    email varchar(150) NOT NULL,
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
    CONSTRAINT uq_app_user_email
        UNIQUE (email),
    CONSTRAINT uq_app_user_user_id_company_id
        UNIQUE (user_id, company_id),
    CONSTRAINT fk_app_user_person
        FOREIGN KEY (person_id)
        REFERENCES public.person (person_id),
    CONSTRAINT fk_app_user_company
        FOREIGN KEY (company_id)
        REFERENCES public.company (company_id),
    CONSTRAINT fk_app_user_status
        FOREIGN KEY (status)
        REFERENCES public.entity_status (status_code),
    CONSTRAINT ck_app_user_email_not_blank
        CHECK (btrim(email) <> ''),
    CONSTRAINT ck_app_user_password_hash_not_blank
        CHECK (btrim(password_hash) <> '')
);
