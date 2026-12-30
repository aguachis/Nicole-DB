CREATE TABLE public.platform_permission (
    permission_code varchar(80) NOT NULL,
    name varchar(100) NOT NULL,
    status char(1) NOT NULL DEFAULT 'A',
    created_at timestamptz(3) NOT NULL DEFAULT statement_timestamp(),

    CONSTRAINT pk_platform_permission PRIMARY KEY (permission_code),
    CONSTRAINT ck_platform_permission_code CHECK (permission_code ~ '^platform[.][a-z]+([.][a-z]+)+$'),
    CONSTRAINT ck_platform_permission_name CHECK (name ~ '[^[:space:]]'),
    CONSTRAINT fk_platform_permission_status FOREIGN KEY (status) REFERENCES public.entity_status (status_code)
);
