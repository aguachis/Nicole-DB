CREATE TABLE public.entity_status (
    status_code char(1) NOT NULL,
    status_name varchar(100) NOT NULL,
    status_description varchar(255),
    is_active boolean NOT NULL DEFAULT true,
    sort_order smallint NOT NULL DEFAULT 0,
    created_at timestamptz(0) NOT NULL DEFAULT statement_timestamp(),
    updated_at timestamptz(0),

    CONSTRAINT pk_entity_status
        PRIMARY KEY (status_code),
    CONSTRAINT uq_entity_status_status_name
        UNIQUE (status_name),
    CONSTRAINT ck_entity_status_name
        CHECK (status_name ~ '[^[:space:]]'),
    CONSTRAINT ck_entity_status_status_code
        CHECK (status_code = 'I' OR status_code = 'A'),
    CONSTRAINT ck_entity_status_sort_order
        CHECK (sort_order BETWEEN 0 AND 255)
);
