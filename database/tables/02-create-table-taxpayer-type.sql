-- El tipo tributario de la empresa es independiente del tipo de persona.
CREATE TABLE public.taxpayer_type (
    taxpayer_type_id char(1) NOT NULL,
    name varchar(50) NOT NULL,
    description varchar(150),
    status char(1) NOT NULL DEFAULT 'A',
    created_at timestamptz(0) NOT NULL DEFAULT statement_timestamp(),
    updated_at timestamptz(0),

    CONSTRAINT pk_taxpayer_type PRIMARY KEY (taxpayer_type_id),
    CONSTRAINT ck_taxpayer_type_domain CHECK (taxpayer_type_id IN ('N', 'S')),
    CONSTRAINT uq_taxpayer_type_name UNIQUE (name),
    CONSTRAINT ck_taxpayer_type_name CHECK (name ~ '[^[:space:]]'),
    CONSTRAINT fk_taxpayer_type_status FOREIGN KEY (status) REFERENCES public.entity_status (status_code)
);
