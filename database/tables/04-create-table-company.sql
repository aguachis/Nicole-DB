CREATE TABLE public.company (
    company_id uuid NOT NULL DEFAULT uuidv7(),
    identification varchar(13) NOT NULL,
    trade_name varchar(150),
    business_name varchar(200) NOT NULL,
    main_address varchar(500),
    email varchar(150),
    is_accounting_required boolean NOT NULL DEFAULT false,
    special_taxpayer varchar(50),
    status char(1) NOT NULL DEFAULT 'A',
    representative_id uuid,
    parent_company_id uuid,
    taxpayer_type varchar(50),
    artisan_qualification varchar(10),
    environment varchar(30) NOT NULL DEFAULT 'TEST',
    currency varchar(3) NOT NULL DEFAULT 'USD',
    timezone varchar(60) NOT NULL DEFAULT 'America/Guayaquil',
    language_code varchar(3) NOT NULL DEFAULT 'es',
    created_by varchar(80) NOT NULL,
    created_at timestamptz(0) NOT NULL DEFAULT statement_timestamp(),
    updated_by varchar(80),
    updated_at timestamptz(0),

    CONSTRAINT pk_company
        PRIMARY KEY (company_id),
    CONSTRAINT ck_company_ruc
        CHECK (identification ~ '^[0-9]{13}$'),
    CONSTRAINT ck_company_business_name_not_blank
        CHECK (business_name ~ '[^[:space:]]'),
    CONSTRAINT ck_company_email
        CHECK (email ~ '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$'),
    CONSTRAINT uq_company_identification
        UNIQUE (identification),
    CONSTRAINT fk_company_parent
        FOREIGN KEY (parent_company_id)
        REFERENCES public.company (company_id),
    CONSTRAINT fk_company_representative
        FOREIGN KEY (representative_id)
        REFERENCES public.person (person_id),
    CONSTRAINT fk_company_status
        FOREIGN KEY (status)
        REFERENCES public.entity_status (status_code),
    CONSTRAINT ck_company_environment
        CHECK (environment IN ('TEST', 'PROD')),
    CONSTRAINT ck_company_currency
        CHECK (currency ~ '^[A-Z]{3}$'),
    CONSTRAINT ck_company_timezone
        CHECK (timezone <> '' AND timezone !~ '[[:space:]]'),
    CONSTRAINT ck_company_language_code
        CHECK (language_code ~ '^[a-z]{2,3}$'),
    CONSTRAINT ck_company_parent_company
        CHECK (parent_company_id IS NULL OR parent_company_id <> company_id)
);
