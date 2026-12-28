CREATE TABLE public.company_branch (
    company_branch_id uuid NOT NULL DEFAULT uuidv7(),
    company_id uuid NOT NULL,
    establishment_code varchar(10) NOT NULL,
    branch_name varchar(150),
    address varchar(300),
    phone varchar(50),
    email varchar(150),
    canton_code varchar(4),
    status char(1) NOT NULL DEFAULT 'A',
    created_by varchar(80) NOT NULL,
    created_at timestamptz(0) NOT NULL DEFAULT statement_timestamp(),
    updated_by varchar(80),
    updated_at timestamptz(0),

    CONSTRAINT pk_company_branch
        PRIMARY KEY (company_branch_id),
    CONSTRAINT uq_company_branch_company_establishment_code
        UNIQUE (company_id, establishment_code),
    CONSTRAINT fk_company_branch_company
        FOREIGN KEY (company_id)
        REFERENCES public.company (company_id),
    CONSTRAINT fk_company_branch_status
        FOREIGN KEY (status)
        REFERENCES public.entity_status (status_code),
    CONSTRAINT ck_company_branch_email
        CHECK (email ~ '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$'),
    CONSTRAINT fk_company_branch_canton
        FOREIGN KEY (canton_code) REFERENCES public.canton (canton_code),
    CONSTRAINT ck_company_branch_establishment_code
        CHECK (establishment_code <> '' AND establishment_code !~ '[[:space:]]')
);
