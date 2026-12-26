CREATE TABLE public.user_company (
    user_company_id uuid NOT NULL DEFAULT uuidv7(),
    user_id uuid NOT NULL,
    company_id uuid NOT NULL,
    is_blocked boolean NOT NULL DEFAULT false,
    status char(1) NOT NULL DEFAULT 'A',
    created_by varchar(80) NOT NULL,
    created_at timestamptz(0) NOT NULL DEFAULT statement_timestamp(),
    updated_by varchar(80),
    updated_at timestamptz(0),

    CONSTRAINT pk_user_company PRIMARY KEY (user_company_id),
    CONSTRAINT uq_user_company_user_company UNIQUE (user_id, company_id),
    CONSTRAINT fk_user_company_user FOREIGN KEY (user_id) REFERENCES public.app_user (user_id),
    CONSTRAINT fk_user_company_company FOREIGN KEY (company_id) REFERENCES public.company (company_id),
    CONSTRAINT fk_user_company_status FOREIGN KEY (status) REFERENCES public.entity_status (status_code)
);

CREATE INDEX ix_user_company_company ON public.user_company (company_id);
