CREATE TABLE public.identification_type (
    identification_type_id char(2) NOT NULL,
    code varchar(32) NOT NULL,
    name varchar(50) NOT NULL,
    description varchar(150),
    min_length smallint NOT NULL,
    max_length smallint NOT NULL,
    is_numeric_only boolean NOT NULL,
    allows_natural_person boolean NOT NULL,
    allows_legal_entity boolean NOT NULL,
    is_billing_allowed boolean NOT NULL,
    status char(1) NOT NULL DEFAULT 'A',
    created_at timestamptz(0) NOT NULL DEFAULT statement_timestamp(),
    updated_at timestamptz(0),

    CONSTRAINT pk_identification_type
        PRIMARY KEY (identification_type_id),
    CONSTRAINT uq_identification_type_code
        UNIQUE (code),
    CONSTRAINT uq_identification_type_name
        UNIQUE (name),
    CONSTRAINT ck_identification_type_length
        CHECK (min_length > 0 AND max_length >= min_length AND max_length <= 20),
    CONSTRAINT ck_identification_type_code
        CHECK (code <> '' AND code = upper(code) AND code !~ '[[:space:]]'),
    CONSTRAINT ck_identification_type_name_not_blank
        CHECK (name ~ '[^[:space:]]'),
    CONSTRAINT ck_identification_type_applicability
        CHECK (allows_natural_person OR allows_legal_entity),
    CONSTRAINT fk_identification_type_status
        FOREIGN KEY (status)
        REFERENCES public.entity_status (status_code)
);
