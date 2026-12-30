CREATE TABLE public.company_emission_point (
    company_emission_point_id uuid NOT NULL DEFAULT uuidv7(),
    company_branch_id uuid NOT NULL,
    emission_point_code varchar(3) NOT NULL,
    name varchar(150),
    status char(1) NOT NULL DEFAULT 'A',
    created_by varchar(80) NOT NULL,
    created_at timestamptz(0) NOT NULL DEFAULT statement_timestamp(),
    updated_by varchar(80),
    updated_at timestamptz(0),

    CONSTRAINT pk_company_emission_point
        PRIMARY KEY (company_emission_point_id),
    CONSTRAINT uq_company_emission_point_branch_emission_point_code
        UNIQUE (company_branch_id, emission_point_code),
    CONSTRAINT fk_company_emission_point_company_branch
        FOREIGN KEY (company_branch_id)
        REFERENCES public.company_branch (company_branch_id),
    CONSTRAINT fk_company_emission_point_status
        FOREIGN KEY (status)
        REFERENCES public.entity_status (status_code),
    CONSTRAINT ck_company_emission_point_name CHECK (name ~ '[^[:space:]]'),
    CONSTRAINT ck_company_emission_point_code CHECK (emission_point_code ~ '^[0-9]{3}$')
);
