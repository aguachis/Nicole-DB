CREATE TABLE public.user_company (
    user_company_id uuid NOT NULL DEFAULT uuidv7(),
    user_id uuid NOT NULL,
    company_id uuid NOT NULL,
    person_id uuid NOT NULL,
    is_blocked boolean NOT NULL DEFAULT false,
    access_reason varchar(300),
    status char(1) NOT NULL DEFAULT 'A',
    created_by varchar(80) NOT NULL,
    created_at timestamptz(0) NOT NULL DEFAULT statement_timestamp(),
    updated_by varchar(80),
    updated_at timestamptz(0),

    CONSTRAINT pk_user_company PRIMARY KEY (user_company_id),
    CONSTRAINT uq_user_company_user_company UNIQUE (user_id, company_id),
    CONSTRAINT ck_user_company_access_reason CHECK (access_reason IS NULL OR access_reason ~ '[^[:space:]]'),
    CONSTRAINT fk_user_company_user FOREIGN KEY (user_id) REFERENCES public.app_user (user_id),
    CONSTRAINT fk_user_company_company FOREIGN KEY (company_id) REFERENCES public.company (company_id),
    CONSTRAINT fk_user_company_person FOREIGN KEY (company_id, person_id)
        REFERENCES public.person (company_id, person_id),
    CONSTRAINT fk_user_company_status FOREIGN KEY (status) REFERENCES public.entity_status (status_code)
);

-- Un bloqueo temporal o la pérdida del último perfil conserva la reserva local.
CREATE UNIQUE INDEX uq_user_company_active_person
    ON public.user_company (company_id, person_id) WHERE status = 'A';

-- Conservar el responsable local aunque su vínculo se inactive después.
ALTER TABLE public.company ADD CONSTRAINT fk_company_setup_completed_by
    FOREIGN KEY (setup_completed_by, company_id) REFERENCES public.user_company (user_id, company_id);
