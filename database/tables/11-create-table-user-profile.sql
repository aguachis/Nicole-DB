CREATE TABLE public.user_profile (
    user_profile_id uuid NOT NULL DEFAULT uuidv7(),
    user_id uuid NOT NULL,
    company_id uuid NOT NULL,
    profile_id uuid NOT NULL,
    status char(1) NOT NULL DEFAULT 'A',
    created_by varchar(80) NOT NULL,
    created_at timestamptz(0) NOT NULL DEFAULT statement_timestamp(),
    updated_by varchar(80),
    updated_at timestamptz(0),

    CONSTRAINT pk_user_profile
        PRIMARY KEY (user_profile_id),
    CONSTRAINT uq_user_profile_user_profile
        UNIQUE (user_id, profile_id),
    CONSTRAINT fk_user_profile_app_user_company
        FOREIGN KEY (user_id, company_id)
        REFERENCES public.app_user (user_id, company_id),
    CONSTRAINT fk_user_profile_profile_company
        FOREIGN KEY (profile_id, company_id)
        REFERENCES public.profile (profile_id, company_id),
    CONSTRAINT fk_user_profile_status
        FOREIGN KEY (status)
        REFERENCES public.entity_status (status_code)
);
