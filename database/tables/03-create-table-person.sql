CREATE TABLE public.person (
    person_id uuid NOT NULL DEFAULT uuidv7(),
    person_type char(1) NOT NULL,
    first_name varchar(200),
    middle_name varchar(80),
    last_name varchar(80),
    legal_name varchar(250) NOT NULL,
    trade_name varchar(250),
    phone varchar(50),
    status char(1) NOT NULL DEFAULT 'A',
    created_by varchar(80) NOT NULL,
    created_at timestamptz(0) NOT NULL DEFAULT statement_timestamp(),
    updated_by varchar(80),
    updated_at timestamptz(0),

    CONSTRAINT pk_person
        PRIMARY KEY (person_id),
    CONSTRAINT ck_person_legal_name_not_blank
        CHECK (btrim(legal_name) <> ''),
    CONSTRAINT ck_person_phone_not_blank
        CHECK (phone IS NULL OR btrim(phone) <> ''),
    CONSTRAINT fk_person_person_type
        FOREIGN KEY (person_type)
        REFERENCES public.person_type (person_type_id),
    CONSTRAINT fk_person_status
        FOREIGN KEY (status)
        REFERENCES public.entity_status (status_code)
);
