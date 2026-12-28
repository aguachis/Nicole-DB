CREATE TABLE public.person_type (
    person_type_id char(1) NOT NULL,
    name varchar(50) NOT NULL,
    description varchar(150),
    status char(1) NOT NULL DEFAULT 'A',
    created_at timestamptz(0) NOT NULL DEFAULT statement_timestamp(),
    updated_at timestamptz(0),

    CONSTRAINT pk_person_type
        PRIMARY KEY (person_type_id),
    CONSTRAINT ck_person_type_domain
        CHECK (person_type_id IN ('N', 'J', 'P')),
    CONSTRAINT uq_person_type_name
        UNIQUE (name),
    CONSTRAINT ck_person_type_name
        CHECK (name ~ '[^[:space:]]'),
    CONSTRAINT fk_person_type_status
        FOREIGN KEY (status)
        REFERENCES public.entity_status (status_code)
);
