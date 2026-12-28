CREATE TABLE public.permission (
    permission_id uuid NOT NULL DEFAULT uuidv7(),
    code varchar(150) NOT NULL,
    name varchar(150) NOT NULL,
    description varchar(250),
    module_code varchar(50) NOT NULL,
    status char(1) NOT NULL DEFAULT 'A',
    created_by varchar(80) NOT NULL,
    created_at timestamptz(0) NOT NULL DEFAULT statement_timestamp(),
    updated_by varchar(80),
    updated_at timestamptz(0),

    CONSTRAINT pk_permission
        PRIMARY KEY (permission_id),
    CONSTRAINT uq_permission_code
        UNIQUE (code),
    CONSTRAINT fk_permission_status
        FOREIGN KEY (status)
        REFERENCES public.entity_status (status_code),
    CONSTRAINT ck_permission_code
        CHECK (code <> '' AND code = lower(code) AND code !~ '[[:space:]]'),
    CONSTRAINT ck_permission_module_code
        CHECK (module_code <> '' AND module_code = split_part(code, '.', 1)),
    CONSTRAINT ck_permission_name_not_blank
        CHECK (name ~ '[^[:space:]]')
);
