CREATE TABLE public.client (
    client_id uuid NOT NULL DEFAULT uuidv7(),
    company_id uuid NOT NULL,
    person_id uuid NOT NULL,
    default_billing_identification_id bigint NOT NULL,
    billing_address varchar(500) NOT NULL,
    phone varchar(50) NOT NULL,
    email varchar(254) NOT NULL,
    credit_limit decimal(18, 2),
    payment_term_days smallint,
    accounts_receivable varchar(20),
    status char(1) NOT NULL DEFAULT 'A',
    remarks varchar(500),
    created_by varchar(80) NOT NULL,
    created_at timestamptz(0) NOT NULL DEFAULT statement_timestamp(),
    updated_by varchar(80),
    updated_at timestamptz(0),

    CONSTRAINT pk_client
        PRIMARY KEY (client_id),
    CONSTRAINT uq_client_company_person
        UNIQUE (company_id, person_id),
    CONSTRAINT uq_client_client_company
        UNIQUE (client_id, company_id),
    CONSTRAINT ck_client_billing_address_not_blank
        CHECK (billing_address ~ '[^[:space:]]'),
    CONSTRAINT ck_client_phone_not_blank
        CHECK (phone ~ '[^[:space:]]'),
    CONSTRAINT ck_client_email
        CHECK (email ~ '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$'),
    CONSTRAINT ck_client_credit_limit
        CHECK (credit_limit IS NULL OR (credit_limit >= 0 AND credit_limit <> 'NaN'::numeric)),
    CONSTRAINT ck_client_payment_term_days
        CHECK (payment_term_days IS NULL OR payment_term_days BETWEEN 0 AND 3650),
    CONSTRAINT fk_client_company
        FOREIGN KEY (company_id)
        REFERENCES public.company (company_id),
    CONSTRAINT fk_client_person
        FOREIGN KEY (company_id, person_id)
        REFERENCES public.person (company_id, person_id),
    CONSTRAINT fk_client_status
        FOREIGN KEY (status)
        REFERENCES public.entity_status (status_code),
    CONSTRAINT fk_client_billing_identity
        FOREIGN KEY (company_id, person_id, default_billing_identification_id)
        REFERENCES public.person_identification (company_id, person_id, person_identification_id)
);
