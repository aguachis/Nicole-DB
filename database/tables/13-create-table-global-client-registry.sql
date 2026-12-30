CREATE TABLE public.person_identification (
    person_identification_id bigint GENERATED ALWAYS AS IDENTITY CONSTRAINT pk_person_identification PRIMARY KEY,
    company_id uuid NOT NULL,
    person_id uuid NOT NULL,
    identification_type_id char(2) NOT NULL,
    identification varchar(20) NOT NULL,
    normalized_identification varchar(20) GENERATED ALWAYS AS (
        upper(translate(identification, ' -.', ''))
    ) STORED NOT NULL,
    is_primary boolean NOT NULL DEFAULT false,
    created_at timestamptz(3) NOT NULL DEFAULT statement_timestamp(),
    created_by_user_id uuid,
    updated_at timestamptz(3),
    updated_by_user_id uuid,

    CONSTRAINT ck_person_identification_normalized
        CHECK (normalized_identification ~ '^[A-Z0-9]+$'),
    CONSTRAINT fk_person_identification_person
        FOREIGN KEY (company_id, person_id)
        REFERENCES public.person (company_id, person_id),
    CONSTRAINT fk_person_identification_type
        FOREIGN KEY (identification_type_id)
        REFERENCES public.identification_type (identification_type_id),
    CONSTRAINT fk_person_identification_created_by
        FOREIGN KEY (created_by_user_id)
        REFERENCES public.app_user (user_id),
    CONSTRAINT fk_person_identification_updated_by
        FOREIGN KEY (updated_by_user_id)
        REFERENCES public.app_user (user_id),
    CONSTRAINT uq_person_identification_type_normalized
        UNIQUE (company_id, identification_type_id, normalized_identification),
    CONSTRAINT uq_person_identification_id_person
        UNIQUE (company_id, person_id, person_identification_id)
);

CREATE UNIQUE INDEX ux_person_identification_one_primary_per_person
    ON public.person_identification (company_id, person_id) WHERE is_primary;
