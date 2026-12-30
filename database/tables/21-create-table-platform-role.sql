CREATE TABLE public.platform_role (
    role_code varchar(50) NOT NULL,
    name varchar(100) NOT NULL,
    status char(1) NOT NULL DEFAULT 'A',
    created_at timestamptz(3) NOT NULL DEFAULT statement_timestamp(),

    CONSTRAINT pk_platform_role PRIMARY KEY (role_code),
    CONSTRAINT ck_platform_role_code CHECK (role_code ~ '^[A-Z][A-Z0-9_]*$'),
    CONSTRAINT ck_platform_role_name CHECK (name ~ '[^[:space:]]'),
    CONSTRAINT fk_platform_role_status FOREIGN KEY (status) REFERENCES public.entity_status (status_code)
);
