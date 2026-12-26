CREATE TABLE public.profile (
    profile_id uuid NOT NULL DEFAULT uuidv7(),
    company_id uuid NOT NULL,
    name varchar(150) NOT NULL,
    description varchar(250),
    status char(1) NOT NULL DEFAULT 'A',
    created_by varchar(80) NOT NULL,
    created_at timestamptz(0) NOT NULL DEFAULT statement_timestamp(),
    updated_by varchar(80),
    updated_at timestamptz(0),

    CONSTRAINT pk_profile
        PRIMARY KEY (profile_id),
    CONSTRAINT uq_profile_company_name
        UNIQUE (company_id, name),
    CONSTRAINT uq_profile_profile_id_company_id
        UNIQUE (profile_id, company_id),
    CONSTRAINT fk_profile_company
        FOREIGN KEY (company_id)
        REFERENCES public.company (company_id),
    CONSTRAINT fk_profile_status
        FOREIGN KEY (status)
        REFERENCES public.entity_status (status_code),
    CONSTRAINT ck_profile_name_not_blank
        CHECK (btrim(name) <> '')
);
